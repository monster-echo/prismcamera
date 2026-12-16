import { webSocket } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { ObsWsConfig } from '../common/Types';
import { AppConstants } from '../common/Constants';

export interface ObsSetupResult {
  ok: boolean;
  message: string;
  sceneName?: string;
}

interface ObsAuthChallenge {
  challenge?: string;
  salt?: string;
}

interface ObsRequestStatus {
  result?: boolean;
  code?: number;
  comment?: string;
}

interface ObsResponseData {
  currentProgramSceneName?: string;
  sceneItemId?: number;
}

interface ObsFfmpegInputSettings {
  is_local_file: boolean;
  input: string;
  input_format: string;
  ffmpeg_options: string;
  buffering_mb: number;
  hw_decode: boolean;
  reconnect_delay_sec: number;
  restart_on_activate: boolean;
  clear_on_media_end: boolean;
}

interface ObsSceneTransform {
  rotation: number;
}

interface ObsOutRequestData {
  sceneName?: string;
  inputName?: string;
  inputKind?: string;
  inputSettings?: ObsFfmpegInputSettings;
  sceneItemEnabled?: boolean;
  sceneItemId?: number;
  sceneItemTransform?: ObsSceneTransform;
  overlay?: boolean;
}

interface ObsIdentifyPayload {
  rpcVersion: number;
  eventSubscriptions: number;
  authentication?: string;
}

interface ObsIdentifyEnvelope {
  op: number;
  d: ObsIdentifyPayload;
}

interface ObsRequestPayload {
  requestType: string;
  requestId: string;
  requestData?: ObsOutRequestData;
}

interface ObsRequestEnvelope {
  op: number;
  d: ObsRequestPayload;
}

interface ObsPacketData {
  rpcVersion?: number;
  authentication?: ObsAuthChallenge;
  requestId?: string;
  requestStatus?: ObsRequestStatus;
  responseData?: ObsResponseData;
}

interface ObsPacket {
  op: number;
  d: ObsPacketData;
}

export class ObsWebSocketClient {
  static parseObsQr(raw: string): ObsWsConfig | null {
    const trimmed = raw.trim();
    if (!trimmed) {
      return null;
    }
    let body = trimmed;
    if (body.startsWith('obsws://')) {
      body = body.substring('obsws://'.length);
    } else if (body.startsWith('ws://')) {
      body = body.substring('ws://'.length);
    }
    const slashIdx = body.indexOf('/');
    const hostPort = slashIdx >= 0 ? body.substring(0, slashIdx) : body;
    const password = slashIdx >= 0 ? decodeURIComponent(body.substring(slashIdx + 1)) : '';

    const colonIdx = hostPort.lastIndexOf(':');
    const host = colonIdx > 0 ? hostPort.substring(0, colonIdx) : hostPort;
    const portNum = colonIdx > 0 ? Number(hostPort.substring(colonIdx + 1)) : AppConstants.DEFAULT_OBS_WS_PORT;
    if (!host || Number.isNaN(portNum) || portNum <= 0 || portNum > 65535) {
      return null;
    }
    return {
      host: host,
      port: portNum,
      password: password,
      sceneInputName: '棱镜相机 Clean Feed'
    };
  }

  private static async sha256Base64(text: string): Promise<string> {
    try {
      const encoder = util.TextEncoder.create('utf-8');
      const bytes = encoder.encodeInto(text);
      const md = cryptoFramework.createMd('SHA256');
      await md.update({ data: bytes });
      const digest = await md.digest();
      return new util.Base64Helper().encodeToStringSync(digest.data);
    } catch (_e) {
      return '';
    }
  }

  static async connectAndSetupCleanFeed(cfg: ObsWsConfig, streamFlvUrl: string,
    rotationDeg: number): Promise<ObsSetupResult> {
    return new Promise<ObsSetupResult>((resolve) => {
      const ws = webSocket.createWebSocket();
      let settled = false;
      let activeScene = '';

      const finish = (res: ObsSetupResult): void => {
        if (settled) {
          return;
        }
        settled = true;
        try {
          ws.close();
        } catch (_e) {}
        resolve(res);
      };

      const timeoutId = setTimeout(() => {
        finish({
          ok: false,
          message: `连接电脑 OBS (${cfg.host}:${cfg.port}) 超时，请确认电脑与手机在同一局域网且已开启 OBS WebSocket 服务`
        });
      }, 6500);

      const clearAndFinish = (res: ObsSetupResult): void => {
        clearTimeout(timeoutId);
        finish(res);
      };

      const buildFfmpegSettings = (): ObsFfmpegInputSettings => {
        const settings: ObsFfmpegInputSettings = {
          is_local_file: false,
          input: streamFlvUrl,
          input_format: 'flv',
          ffmpeg_options: 'fflags=nobuffer flags=low_delay probesize=32768 analyzeduration=0',
          buffering_mb: 0,
          hw_decode: true,
          reconnect_delay_sec: 1,
          restart_on_activate: true,
          clear_on_media_end: false
        };
        return settings;
      };

      ws.on('message', async (_err, value: string | ArrayBuffer) => {
        if (typeof value !== 'string') {
          return;
        }
        let pkt: ObsPacket | null = null;
        try {
          pkt = JSON.parse(value) as ObsPacket;
        } catch (_e) {
          return;
        }
        if (!pkt) {
          return;
        }

        if (pkt.op === 0) {
          let authToken = '';
          const authObj = pkt.d.authentication;
          if (authObj && authObj.challenge && authObj.salt) {
            if (!cfg.password) {
              clearAndFinish({ ok: false, message: '电脑 OBS 开启了密码保护，请扫码或填入 WebSocket 密码' });
              return;
            }
            const secret = await ObsWebSocketClient.sha256Base64(cfg.password + authObj.salt);
            authToken = await ObsWebSocketClient.sha256Base64(secret + authObj.challenge);
          }

          const identifyPayload: ObsIdentifyPayload = {
            rpcVersion: 1,
            eventSubscriptions: 0
          };
          if (authToken) {
            identifyPayload.authentication = authToken;
          }
          const env: ObsIdentifyEnvelope = { op: 1, d: identifyPayload };
          ws.send(JSON.stringify(env));
          return;
        }

        if (pkt.op === 2) {
          const reqEnv: ObsRequestEnvelope = {
            op: 6,
            d: {
              requestType: 'GetCurrentProgramScene',
              requestId: 'req_get_scene'
            }
          };
          ws.send(JSON.stringify(reqEnv));
          return;
        }

        if (pkt.op === 7) {
          const reqId = pkt.d.requestId || '';
          const status = pkt.d.requestStatus;
          if (reqId === 'req_get_scene') {
            if (!status?.result || !pkt.d.responseData?.currentProgramSceneName) {
              clearAndFinish({ ok: false, message: '未能获取电脑 OBS 当前场景名称' });
              return;
            }
            activeScene = pkt.d.responseData.currentProgramSceneName;
            const createEnv: ObsRequestEnvelope = {
              op: 6,
              d: {
                requestType: 'CreateInput',
                requestId: 'req_create_input',
                requestData: {
                  sceneName: activeScene,
                  inputName: cfg.sceneInputName,
                  inputKind: 'ffmpeg_source',
                  inputSettings: buildFfmpegSettings(),
                  sceneItemEnabled: true
                }
              }
            };
            ws.send(JSON.stringify(createEnv));
            return;
          }

          if (reqId === 'req_create_input') {
            if (status?.result) {
              const itemId = pkt.d.responseData?.sceneItemId;
              if (itemId !== undefined && rotationDeg !== 0) {
                const rotEnv: ObsRequestEnvelope = {
                  op: 6,
                  d: {
                    requestType: 'SetSceneItemTransform',
                    requestId: 'req_rot',
                    requestData: {
                      sceneName: activeScene,
                      sceneItemId: itemId,
                      sceneItemTransform: { rotation: rotationDeg }
                    }
                  }
                };
                ws.send(JSON.stringify(rotEnv));
              }
              clearAndFinish({
                ok: true,
                sceneName: activeScene,
                message: `已在电脑 OBS 场景「${activeScene}」自动建好 0MB 缓冲硬解媒体源`
              });
              return;
            }

            if (status?.code === 601) {
              const updateEnv: ObsRequestEnvelope = {
                op: 6,
                d: {
                  requestType: 'SetInputSettings',
                  requestId: 'req_update_input',
                  requestData: {
                    inputName: cfg.sceneInputName,
                    inputSettings: buildFfmpegSettings(),
                    overlay: true
                  }
                }
              };
              ws.send(JSON.stringify(updateEnv));
              return;
            }

            clearAndFinish({
              ok: false,
              message: `OBS 创建媒体源失败（${status?.code ?? 0}）：${status?.comment ?? ''}`
            });
            return;
          }

          if (reqId === 'req_update_input') {
            clearAndFinish({
              ok: true,
              sceneName: activeScene,
              message: `已同步更新电脑 OBS「${cfg.sceneInputName}」流地址与零缓冲参数`
            });
          }
        }
      });

      ws.on('close', (_err, res) => {
        if (!settled) {
          const reason = res?.code === 4009 ? 'OBS WebSocket 密码错误，请重新扫码' : 'OBS 连接已关闭';
          clearAndFinish({ ok: false, message: reason });
        }
      });

      ws.on('error', () => {
        clearAndFinish({
          ok: false,
          message: `无法连接 ${cfg.host}:${cfg.port}，请在电脑 OBS 顶部菜单「工具 -> WebSocket 服务器设置」勾选开启服务`
        });
      });

      ws.connect(`ws://${cfg.host}:${cfg.port}`);
    });
  }
}
