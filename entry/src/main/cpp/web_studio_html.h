#ifndef PRISM_CAM_WEB_STUDIO_HTML_H
#define PRISM_CAM_WEB_STUDIO_HTML_H

namespace prismcam {

/**
 * Desktop Web Studio (/studio) WITH Live Dual-Engine Hardware-Decoded Preview & Interactive Canvas Layer Editor!
 * - Zero external CDN/libraries: pure offline WebCodecs (SecureContext / localhost) + verified fixed ISO-BMFF fMP4 MSE
 *   fallback (LAN HTTP http://192.168.x.x:9000/studio) with 0% extra phone encoding load.
 * - Real app brand logo served from /logo.png, full bidirectional state sync with active highlights on every control,
 *   and direct mouse drag-and-drop layer editing over the live monitor stage.
 */
static const char kWebStudioHtml[] = R"HTML(<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<link rel="icon" type="image/png" href="/logo.png" />
<title>棱镜相机 Studio</title>
<style>
:root{
  --bg:#0b0c11;--panel:#14161f;--card:#1b1e2a;--card2:#232737;--line:rgba(255,255,255,.09);
  --txt:#f4f6fb;--mut:#8d95ab;--acc:#4f7cff;--acc-soft:rgba(79,124,255,.22);
  --ok:#34d399;--warn:#f59e0b;--danger:#ef4444;--cyan:#38bdf8;
}
*{box-sizing:border-box;margin:0;padding:0;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC","Helvetica Neue",sans-serif}
html,body{height:100%;background:var(--bg);color:var(--txt);overflow:hidden;-webkit-font-smoothing:antialiased}
.top{height:56px;display:flex;align-items:center;justify-content:space-between;padding:0 18px;border-bottom:1px solid var(--line);background:#11131b;gap:12px}
.brand{display:flex;align-items:center;gap:10px;font-weight:700;font-size:15px;min-width:0}
.mark-img{width:30px;height:30px;border-radius:8px;object-fit:cover;box-shadow:0 4px 12px rgba(0,0,0,.45);border:1px solid rgba(255,255,255,.14);flex-shrink:0}
.gpu-tag{font-size:11px;color:var(--mut);font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.meta{display:flex;align-items:center;gap:8px;flex-wrap:nowrap}
.pill{display:inline-flex;align-items:center;gap:7px;padding:6px 12px;border-radius:999px;background:var(--card);border:1px solid var(--line);font-size:12px;color:var(--txt);font-variant-numeric:tabular-nums;white-space:nowrap}
.dot{width:8px;height:8px;border-radius:50%;background:var(--ok);box-shadow:0 0 8px var(--ok)}
.dot.warn{background:var(--warn);box-shadow:0 0 8px var(--warn)}
.dot.off{background:var(--danger);box-shadow:0 0 8px var(--danger)}
select.sel{background:var(--card);color:var(--txt);border:1px solid var(--line);border-radius:9px;padding:7px 10px;font-size:12px;outline:none;cursor:pointer}
select.sel:focus{border-color:var(--acc)}
.btn{background:var(--card);color:var(--txt);border:1px solid var(--line);border-radius:9px;padding:7px 11px;font-size:12px;font-weight:500;cursor:pointer;transition:background .14s,border-color .14s,color .14s,box-shadow .14s;display:inline-flex;align-items:center;justify-content:center;gap:5px;user-select:none}
.btn:hover{border-color:rgba(255,255,255,.26);background:var(--card2)}
.btn.on{background:var(--acc);border-color:#7298ff;color:#fff;box-shadow:0 0 0 2px rgba(79,124,255,.28)}
.btn.warn-on{background:rgba(245,158,11,.22);border-color:var(--warn);color:#fde68a}
.btn.danger{color:#fca5a5;border-color:rgba(239,68,68,.28)}
.btn.danger:hover{background:rgba(239,68,68,.18);border-color:rgba(239,68,68,.55)}
.btn.sm{padding:5px 9px;font-size:11px;border-radius:7px}
.main{display:grid;grid-template-columns:1fr 372px;height:calc(100vh - 56px)}
.stage{display:flex;flex-direction:column;align-items:center;justify-content:center;padding:16px 20px;background:radial-gradient(circle at 50% 42%,#191d2e 0%,#090a0f 76%);position:relative;overflow:hidden;min-width:0}
.monitor{position:relative;display:inline-flex;align-items:center;justify-content:center;max-width:100%;max-height:calc(100vh - 134px);border-radius:16px;overflow:hidden;background:#050609;box-shadow:0 24px 64px rgba(0,0,0,.65);border:1px solid rgba(255,255,255,.11);line-height:0}
#liveCv,#liveVid{display:none;max-width:100%;max-height:calc(100vh - 136px);width:auto;height:auto;object-fit:contain;background:#000}
#stageOverlay{position:absolute;left:0;top:0;pointer-events:none;z-index:4}
#stageOverlay.interactive{pointer-events:auto}
.hit-box{position:absolute;border:1.5px dashed rgba(255,255,255,.28);border-radius:10px;cursor:grab;transition:border-color .12s,background .12s;touch-action:none}
.hit-box:hover{border-color:rgba(56,189,248,.72);background:rgba(56,189,248,.06)}
.hit-box.sel{border:2px dashed var(--cyan);background:rgba(56,189,248,.10);box-shadow:0 0 0 1px rgba(0,0,0,.45),0 0 14px rgba(56,189,248,.24)}
.hit-box.dragging{cursor:grabbing;border-style:solid}
.hit-tag{position:absolute;left:0;top:-22px;background:rgba(14,19,30,.92);color:#e0f2fe;border:1px solid rgba(56,189,248,.55);font-size:10px;font-weight:600;padding:2px 6px;border-radius:5px;white-space:nowrap;line-height:1.3;pointer-events:none}
.stage-bar{margin-top:12px;display:flex;align-items:center;gap:8px;font-size:12px;color:var(--mut);flex-wrap:wrap;justify-content:center}
.engine-badge{padding:3px 8px;border-radius:999px;background:rgba(255,255,255,.06);border:1px solid var(--line);font-size:11px;color:#cbd5e1}
.side{background:var(--panel);border-left:1px solid var(--line);display:flex;flex-direction:column;overflow:hidden}
.tabs{display:grid;grid-template-columns:repeat(4,1fr);gap:6px;padding:12px 14px;border-bottom:1px solid var(--line)}
.tab{background:transparent;border:1px solid transparent;color:var(--mut);padding:8px 4px;border-radius:9px;font-size:12px;font-weight:600;cursor:pointer;transition:.14s}
.tab:hover{color:var(--txt);background:rgba(255,255,255,.04)}
.tab.active{background:var(--acc);color:#fff;border-color:#7298ff}
.pane{flex:1;overflow-y:auto;padding:14px;display:none;flex-direction:column;gap:12px}
.pane.active{display:flex}
.pane::-webkit-scrollbar{width:6px}
.pane::-webkit-scrollbar-thumb{background:rgba(255,255,255,.14);border-radius:99px}
.box{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:12px;display:flex;flex-direction:column;gap:10px}
.lbl{font-size:12px;color:var(--mut);display:flex;justify-content:space-between;align-items:center;gap:8px}
.lbl b{color:var(--txt);font-weight:600}
.val{color:#cbd5e1;font-variant-numeric:tabular-nums;font-size:11px}
.row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:7px}
.grid3{display:grid;grid-template-columns:repeat(3,1fr);gap:7px}
.grid4{display:grid;grid-template-columns:repeat(4,1fr);gap:6px}
input[type=range]{width:100%;accent-color:var(--acc);cursor:pointer;height:5px}
input.txt{width:100%;background:#11131b;color:var(--txt);border:1px solid var(--line);border-radius:8px;padding:7px 10px;font-size:12px;outline:none}
input.txt:focus{border-color:var(--acc)}
.vu{height:7px;border-radius:99px;background:#0e1018;overflow:hidden}
.vu>div{height:100%;width:0;background:linear-gradient(90deg,#34d399,#f59e0b,#ef4444);transition:width .08s}
.banner{padding:8px 12px;border-radius:9px;background:rgba(245,158,11,.14);border:1px solid rgba(245,158,11,.35);color:#fde68a;font-size:12px;display:none}
.gpu-lock{opacity:.38;pointer-events:none}
.swatches{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
.swatch{width:24px;height:24px;border-radius:50%;border:2px solid rgba(255,255,255,.16);cursor:pointer;transition:.12s;padding:0;background:none}
.swatch.on{border-color:#fff;box-shadow:0 0 0 2px var(--acc);transform:scale(1.1)}
.bg-chip{height:30px;border-radius:8px;border:1.5px solid rgba(255,255,255,.14);cursor:pointer;font-size:11px;font-weight:600;color:#fff;text-shadow:0 1px 3px rgba(0,0,0,.65);display:flex;align-items:center;justify-content:center}
.bg-chip.on{border-color:#fff;box-shadow:0 0 0 2px var(--acc)}
.emoji-btn{font-size:17px;padding:5px 0;background:#131621;border:1px solid var(--line);border-radius:8px;cursor:pointer;transition:.12s}
.emoji-btn:hover{background:var(--card2)}
.emoji-btn.on{background:var(--acc-soft);border-color:var(--acc);box-shadow:0 0 0 1px var(--acc)}
.layer-list{display:flex;flex-direction:column;gap:6px}
.layer-row{display:flex;align-items:center;gap:8px;padding:7px 9px;border-radius:10px;background:#141722;border:1px solid var(--line);cursor:pointer;transition:.12s}
.layer-row:hover{border-color:rgba(255,255,255,.22)}
.layer-row.sel{background:var(--acc-soft);border-color:var(--acc)}
.layer-ic{width:26px;height:26px;border-radius:7px;background:rgba(255,255,255,.07);display:grid;place-items:center;font-size:13px;flex-shrink:0}
.layer-meta{flex:1;min-width:0}
.layer-name{font-size:12px;font-weight:600;color:var(--txt);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.layer-sub{font-size:10px;color:var(--mut);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.icon-btn{width:28px;height:28px;border-radius:7px;border:1px solid transparent;background:rgba(255,255,255,.05);color:#cbd5e1;display:grid;place-items:center;cursor:pointer;flex-shrink:0;transition:.12s}
.icon-btn:hover{background:rgba(255,255,255,.12);color:#fff}
.icon-btn.on{color:var(--cyan);background:rgba(56,189,248,.14);border-color:rgba(56,189,248,.35)}
.icon-btn.off{color:#64748b;opacity:.65}
.icon-btn.del:hover{color:#fca5a5;background:rgba(239,68,68,.18)}
.scene-item{position:relative;display:flex;align-items:center}
.scene-item .btn{width:100%}
.scene-del{position:absolute;right:4px;top:50%;transform:translateY(-50%);width:20px;height:20px;border-radius:5px;border:none;background:rgba(0,0,0,.35);color:#cbd5e1;font-size:12px;cursor:pointer;display:grid;place-items:center}
.scene-del:hover{background:var(--danger);color:#fff}
.toast{position:fixed;left:50%;bottom:22px;transform:translateX(-50%);background:rgba(15,18,28,.94);color:#fff;border:1px solid rgba(255,255,255,.16);padding:8px 16px;border-radius:999px;font-size:12px;z-index:50;opacity:0;pointer-events:none;transition:opacity .18s}
.toast.show{opacity:1}
@media(max-width:900px){.main{grid-template-columns:1fr;grid-template-rows:1fr 370px}.side{border-left:none;border-top:1px solid var(--line)}}
</style>
</head>
<body>
<div class="top">
  <div class="brand">
    <img src="/logo.png" alt="棱镜相机" class="mark-img" onerror="this.style.display='none'" />
    <span>棱镜相机 Studio</span>
    <span id="gpuTag" class="gpu-tag"></span>
  </div>
  <div class="meta">
    <select id="presetSel" class="sel" onchange="onPresetChange(this.value)">
      <option value="v_1080p60">9:16 竖屏 1080P 60fps</option>
      <option value="v_1080p30">9:16 竖屏 1080P 30fps</option>
      <option value="v_720p30">9:16 竖屏 720P 30fps</option>
      <option value="h_1080p60">16:9 横屏 1080P 60fps</option>
      <option value="h_1080p30">16:9 横屏 1080P 30fps</option>
      <option value="h_720p30">16:9 横屏 720P 30fps</option>
      <option value="h_4k30">16:9 横屏 4K 30fps</option>
      <option value="q_1080p60">4:3 方屏 1080P 60fps</option>
      <option value="q_1080p30">4:3 方屏 1080P 30fps</option>
      <option value="q_720p30">4:3 方屏 720P 30fps</option>
    </select>
    <button class="btn" id="micBtn" onclick="toggleMic()">麦克风: 关</button>
    <button class="btn" onclick="copyObs('/live.flv','OBS 媒体源')">复制媒体源</button>
    <button class="btn" onclick="copyObs('/live','OBS 浏览器源')">复制浏览器源</button>
    <span class="pill"><span class="dot" id="liveDot"></span><span id="statTxt">连接中…</span></span>
  </div>
</div>

<div class="main">
  <div class="stage">
    <div class="monitor" id="monitorBox">
      <canvas id="liveCv"></canvas>
      <video id="liveVid" autoplay muted playsinline></video>
      <div id="stageOverlay"></div>
    </div>
    <div class="stage-bar">
      <span class="engine-badge" id="engineBadge">准备中</span>
      <span id="previewState">正在拉取实时画面…</span>
      <button class="btn sm" id="guidesBtn" onclick="toggleStageGuides()">图层拖拽框: 关</button>
      <button class="btn sm" onclick="restartPreview()">重连预览</button>
      <button class="btn sm" id="freezeBtn" onclick="onToggleFreeze()">定格画面</button>
      <button class="btn sm" onclick="cmd('reset_all',{})">恢复默认</button>
    </div>
  </div>

  <div class="side">
    <div class="tabs">
      <button class="tab active" data-tab="cam" onclick="openTab('cam',this)">构图</button>
      <button class="tab" data-tab="ai" onclick="openTab('ai',this)">人像特效</button>
      <button class="tab" data-tab="color" onclick="openTab('color',this)">调色</button>
      <button class="tab" data-tab="layer" onclick="openTab('layer',this)">场景图层</button>
    </div>

    <div id="gpuBanner" class="banner" style="margin:10px 14px 0">硬件 GPU/AI 不可用，特效控件已自动禁用</div>

    <!-- Tab 1: Framing & Lens -->
    <div class="pane active" id="pane-cam">
      <div class="box">
        <div class="lbl"><b>光学焦段与前后镜头</b></div>
        <div class="grid2">
          <button class="btn" data-lens="ultra" onclick="pickLens('ultra')">0.6× 超广角</button>
          <button class="btn" data-lens="wide" onclick="pickLens('wide')">1× 主摄</button>
          <button class="btn" data-lens="macro" onclick="pickLens('macro')">3.5× 长焦微距</button>
          <button class="btn" data-lens="front" onclick="pickLens('front')">前置镜头</button>
        </div>
      </div>
      <div class="box gpu-ctl">
        <div class="lbl"><b>镜像与旋转</b></div>
        <div class="grid3">
          <button class="btn" id="mirrorBtn" onclick="onToggleMirror()">左右镜像</button>
          <button class="btn" id="rotateBtn" onclick="onRotate90()">旋转 0°</button>
          <button class="btn" onclick="cmd('reset_framing',{})">复位</button>
        </div>
        <div class="lbl"><span>画面缩放</span><span class="val" id="vZoom">1.0×</span></div>
        <input id="rZoom" type="range" min="1" max="3" step="0.05" value="1" oninput="vZoom.textContent=Number(this.value).toFixed(1)+'×';param('zoom',+this.value)" />
      </div>
      <div class="box">
        <div class="lbl"><b>麦克风音频</b><button class="btn sm" id="nrBtn" onclick="onToggleNr()">降噪: 关</button></div>
        <div class="lbl"><span>麦克风增益</span><span class="val" id="vGain">100%</span></div>
        <input id="rGain" type="range" min="0" max="200" value="100" oninput="vGain.textContent=this.value+'%';cmd('audio_gain',{gain:+this.value})" />
        <div class="vu"><div id="vuFill"></div></div>
      </div>
    </div>

    <!-- Tab 2: Real AI Background & Face FX -->
    <div class="pane" id="pane-ai">
      <div class="box ai-ctl">
        <div class="lbl"><b>AI 实时人像背景（GPU 神经网络）</b></div>
        <div class="grid2">
          <button class="btn" data-bg="0" onclick="pickBg(0)">原背景</button>
          <button class="btn" data-bg="1" onclick="pickBg(1)">浅景深虚化</button>
          <button class="btn" data-bg="2" onclick="pickBg(2)">隐私重度虚化</button>
          <button class="btn" data-bg="3" onclick="pickBg(3)">虚拟绿幕</button>
          <button class="btn" style="grid-column:span 2" data-bg="4" onclick="pickBg(4)">替换纯色/渐变棚拍背景</button>
        </div>
        <div class="lbl"><span>AI 人物描边</span><span class="val" id="vOutline">0%</span></div>
        <input id="rOutline" type="range" min="0" max="100" value="0" oninput="vOutline.textContent=this.value+'%';param('bgOutline',+this.value)" />
        <div class="swatches" id="outlineSwatches"></div>
        <div class="lbl"><span>AI 聚光灯</span><span class="val" id="vSpot">0%</span></div>
        <input id="rSpot" type="range" min="0" max="100" value="0" oninput="vSpot.textContent=this.value+'%';param('spotlight',+this.value)" />
      </div>
      <div class="box hair-ctl">
        <div class="lbl"><b>AI 实时染发（GPU 神经网络）</b><span class="val" id="hairActiveName">原发</span></div>
        <div class="grid3" id="hairColorGrid"></div>
        <div class="lbl"><span>染发强度</span><span class="val" id="vHair">82%</span></div>
        <input id="rHair" type="range" min="0" max="100" value="82" oninput="vHair.textContent=this.value+'%';param('hairIntensity',+this.value)" />
      </div>
      <div class="box gpu-ctl">
        <div class="lbl"><b>美颜与塑形</b></div>
        <div class="lbl"><span>磨皮柔肤</span><span class="val" id="vRet">0%</span></div>
        <input id="rRet" type="range" min="0" max="100" value="0" oninput="vRet.textContent=this.value+'%';param('retouch',+this.value)" />
        <div class="lbl"><span>自然美白</span><span class="val" id="vWhiten">0%</span></div>
        <input id="rWhiten" type="range" min="0" max="100" value="0" oninput="vWhiten.textContent=this.value+'%';param('beautyWhiten',+this.value)" />
        <div class="lbl"><span>自然瘦脸</span><span class="val" id="vSlim">0%</span></div>
        <input id="rSlim" type="range" min="0" max="100" value="0" oninput="vSlim.textContent=this.value+'%';param('beautySlim',+this.value)" />
        <div class="lbl"><span>自然大眼</span><span class="val" id="vEye">0%</span></div>
        <input id="rEye" type="range" min="0" max="100" value="0" oninput="vEye.textContent=this.value+'%';param('beautyEye',+this.value)" />
      </div>
      <div class="box gpu-ctl">
        <div class="lbl"><b>人脸与趣味特效</b></div>
        <div class="grid2">
          <button class="btn" data-effect="0" onclick="pickEffect(0)">原画</button>
          <button class="btn" data-effect="1" onclick="pickEffect(1)">人脸跟随</button>
          <button class="btn" data-effect="2" onclick="pickEffect(2)">Emoji 遮脸</button>
          <button class="btn" data-effect="3" onclick="pickEffect(3)">大头趣味</button>
          <button class="btn" data-effect="4" onclick="pickEffect(4)">背景黑白</button>
          <button class="btn" data-effect="5" onclick="pickEffect(5)">8-Bit 像素</button>
          <button class="btn" style="grid-column:span 2" data-effect="6" onclick="pickEffect(6)">手绘素描</button>
        </div>
        <div id="emojiFaceRow" class="grid3" style="display:none;grid-template-columns:repeat(6,1fr)"></div>
      </div>
    </div>

    <!-- Tab 3: Color & .cube LUT -->
    <div class="pane" id="pane-color">
      <div class="box gpu-ctl">
        <div class="lbl"><b>内置电影级 .cube 调色</b><span class="val" id="lutActiveName">原片</span></div>
        <div class="grid3" id="cubeAssetGrid"></div>
        <div class="lbl" style="margin-top:2px"><span>快捷风格滤镜</span></div>
        <div class="grid3">
          <button class="btn sm" data-lut="0" onclick="pickLut(0)">原片</button>
          <button class="btn sm" data-lut="1" onclick="pickLut(1)">Pop</button>
          <button class="btn sm" data-lut="2" onclick="pickLut(2)">Warm</button>
          <button class="btn sm" data-lut="3" onclick="pickLut(3)">Cool</button>
          <button class="btn sm" data-lut="4" onclick="pickLut(4)">Sunset</button>
          <button class="btn sm" data-lut="5" onclick="pickLut(5)">Cinema</button>
          <button class="btn sm" data-lut="6" onclick="pickLut(6)">Quiet</button>
          <button class="btn sm" data-lut="7" onclick="pickLut(7)">B&amp;W</button>
          <button class="btn sm" data-lut="8" onclick="pickLut(8)">Green+</button>
        </div>
        <div class="lbl"><span>LUT 强度</span><span class="val" id="vLut">85%</span></div>
        <input id="rLut" type="range" min="0" max="100" value="85" oninput="vLut.textContent=this.value+'%';param('lutIntensity',+this.value)" />
        <label class="btn" style="text-align:center">导入电脑 .cube 调色文件<input type="file" accept=".cube,.txt" style="display:none" onchange="uploadCube(this)" /></label>
      </div>
      <div class="box gpu-ctl">
        <div class="lbl"><b>精细色彩调节</b><button class="btn sm" onclick="cmd('reset_color',{})">复位</button></div>
        <div class="lbl"><span>曝光</span><span class="val" id="vExp">0.0</span></div>
        <input id="rExp" type="range" min="-2" max="2" step="0.1" value="0" oninput="vExp.textContent=Number(this.value).toFixed(1);param('exposureEv',+this.value)" />
        <div class="lbl"><span>色温</span><span class="val" id="vWb">0</span></div>
        <input id="rWb" type="range" min="-100" max="100" value="0" oninput="vWb.textContent=this.value;param('wbTemp',+this.value)" />
        <div class="lbl"><span>色调</span><span class="val" id="vTint">0</span></div>
        <input id="rTint" type="range" min="-100" max="100" value="0" oninput="vTint.textContent=this.value;param('wbTint',+this.value)" />
        <div class="lbl"><span>饱和度</span><span class="val" id="vSat">100%</span></div>
        <input id="rSat" type="range" min="0" max="200" value="100" oninput="vSat.textContent=this.value+'%';param('saturation',+this.value)" />
        <div class="lbl"><span>对比度</span><span class="val" id="vCon">100%</span></div>
        <input id="rCon" type="range" min="50" max="180" value="100" oninput="vCon.textContent=this.value+'%';param('contrast',+this.value)" />
        <div class="lbl"><span>锐化</span><span class="val" id="vSharp">10%</span></div>
        <input id="rSharp" type="range" min="0" max="100" value="10" oninput="vSharp.textContent=this.value+'%';param('sharpness',+this.value)" />
      </div>
    </div>

    <!-- Tab 4: Scenes & Full Canvas Layer Editor -->
    <div class="pane" id="pane-layer">
      <div class="box gpu-ctl">
        <div class="lbl"><b>场景模板</b><span class="val">点击一键套用</span></div>
        <div class="grid2">
          <button class="btn" data-scene="blank" onclick="pickScene('blank')">纯净机位</button>
          <button class="btn" data-scene="podcast" onclick="pickScene('podcast')">播客</button>
          <button class="btn" data-scene="meet" onclick="pickScene('meet')">会议</button>
          <button class="btn" data-scene="presentation" onclick="pickScene('presentation')">画中画</button>
          <button class="btn" data-scene="studio_solid" onclick="pickScene('studio_solid')">纯色棚拍</button>
          <button class="btn" data-scene="greenscreen" onclick="pickScene('greenscreen')">绿幕画框</button>
        </div>
        <div id="customScenesWrap" style="display:none;flex-direction:column;gap:6px">
          <div class="lbl"><span>自定义场景</span></div>
          <div id="customScenesGrid" class="grid2"></div>
        </div>
        <div class="row" style="flex-wrap:nowrap">
          <input id="newSceneName" class="txt" placeholder="输入新场景名称…" />
          <button class="btn sm" style="white-space:nowrap" onclick="saveSceneFromWeb()">保存当前</button>
        </div>
      </div>

      <div class="box gpu-ctl">
        <div class="lbl">
          <b>图层管理</b>
          <div class="row" style="gap:5px">
            <button class="btn sm" onclick="addCustom('text')">+ 文字</button>
            <button class="btn sm" onclick="addCustom('sticker')">+ 贴纸</button>
          </div>
        </div>
        <div class="layer-list" id="layerList"></div>
      </div>

      <div class="box gpu-ctl" id="layerInspector"></div>
    </div>
  </div>
</div>
<div class="toast" id="toastEl"></div>

<script>
const ACCENTS = ['#ffffff','#38bdf8','#f59e0b','#fb7185','#34d399','#a78bfa'];
const STUDIO_BGS = [
  {name:'暗夜蓝', a:'#111827', b:'#030712'},
  {name:'深海蓝', a:'#1e3a8a', b:'#0f172a'},
  {name:'播客暖', a:'#7c2d12', b:'#1e1b4b'},
  {name:'松林绿', a:'#064e3b', b:'#022c22'},
  {name:'电音紫', a:'#4c1d95', b:'#1e1b4b'},
  {name:'极简灰', a:'#e2e8f0', b:'#cbd5e1'}
];
const STICKERS = ['✨','🔥','🎙️','🎬','💡','🚀','❤️','👏'];
const EMOJI_FACES = ['😎','🤖','🐱','🦊','🎭','👽'];
const HAIR_COLORS = [
  {id:0, name:'原发', hex:'#334155'},
  {id:1, name:'金发', hex:'#f5c542'},
  {id:2, name:'亮黄', hex:'#ffe04a'},
  {id:3, name:'银灰', hex:'#dce4f2'},
  {id:4, name:'亚麻棕', hex:'#c28352'},
  {id:5, name:'酒红', hex:'#c8284e'},
  {id:6, name:'雾霾蓝', hex:'#5b9df5'},
  {id:7, name:'樱花粉', hex:'#ff8fb8'},
  {id:8, name:'极光紫', hex:'#a678fa'}
];
const CUBE_ASSETS = [
  {id:'kodak', name:'Kodak 2383'},
  {id:'portra', name:'Portra 400'},
  {id:'neutral', name:'Neutral'},
  {id:'vivid', name:'清透'},
  {id:'warm_film', name:'暖影'},
  {id:'cool_cinema', name:'冷影'},
  {id:'golden', name:'暖食'},
  {id:'moody', name:'雾气'},
  {id:'cream', name:'奶油'},
  {id:'fresh', name:'清晨'},
  {id:'night', name:'夜色'}
];
const EYE_ON_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M1 12s4-7 11-7 11 7 11 7-4 7-11 7-11-7-11-7z"/><circle cx="12" cy="12" r="3"/></svg>';
const EYE_OFF_SVG = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M17.94 17.94A10.94 10.94 0 0 1 12 19c-7 0-11-7-11-7a21.8 21.8 0 0 1 5.06-5.94M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 7 11 7a21.8 21.8 0 0 1-2.16 3.19"/><line x1="1" y1="1" x2="23" y2="23"/></svg>';
const TRASH_SVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14H6L5 6"/><path d="M10 11v6M14 11v6M9 6V4h6v2"/></svg>';

let audioOn = false;
let audioNrOn = false;
let lastState = null;
let studio = {};
let streamW = 1080, streamH = 1920;
let previewAbort = null;
let stageGuidesOn = false;
let currentTab = 'cam';
let lastLayerListFp = '';
let lastInspectorKey = '';
let lastCustomScenesFp = '';
let dragState = null;
let dragHoldUntil = 0;
let dragHoldTarget = null;
let toastTimer = null;

function showToast(msg){
  const el = document.getElementById('toastEl');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(()=>el.classList.remove('show'), 2000);
}

function escHtml(s){
  return String(s||'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
}

function initStaticPickers(){
  const os = document.getElementById('outlineSwatches');
  os.innerHTML = ACCENTS.map((c,i)=>`<button class="swatch" data-outline-color="${i}" style="background:${c}" title="描边色 ${i+1}" onclick="pickOutlineColor(${i})"></button>`).join('');
  const hg = document.getElementById('hairColorGrid');
  hg.innerHTML = HAIR_COLORS.map(h=>`<button class="btn sm" data-hair="${h.id}" onclick="pickHair(${h.id})"><span style="width:10px;height:10px;border-radius:50%;background:${h.hex};border:1px solid rgba(255,255,255,.35);flex-shrink:0"></span><span>${h.name}</span></button>`).join('');
  const ef = document.getElementById('emojiFaceRow');
  ef.innerHTML = EMOJI_FACES.map((e,i)=>`<button class="emoji-btn" data-emoji-face="${i}" onclick="pickEmojiFace(${i})">${e}</button>`).join('');
  const cg = document.getElementById('cubeAssetGrid');
  cg.innerHTML = CUBE_ASSETS.map(a=>`<button class="btn sm" data-lut-asset="${a.id}" onclick="pickLutAsset('${a.id}')">${a.name}</button>`).join('');
  document.querySelectorAll('input[type=range]').forEach(bindRangeDragFlag);
}

function bindRangeDragFlag(inp){
  if(!inp || inp.dataset.dragBound) return;
  inp.dataset.dragBound = '1';
  inp.addEventListener('pointerdown', ()=>{ inp.dataset.dragging='1'; });
  inp.addEventListener('pointerup', ()=>{ inp.dataset.dragging=''; });
  inp.addEventListener('pointercancel', ()=>{ inp.dataset.dragging=''; });
  inp.addEventListener('blur', ()=>{ inp.dataset.dragging=''; });
}

function openTab(id, el){
  currentTab = id;
  document.querySelectorAll('.tab').forEach(t=>t.classList.remove('active'));
  document.querySelectorAll('.pane').forEach(p=>p.classList.remove('active'));
  el.classList.add('active');
  document.getElementById('pane-'+id).classList.add('active');
  if(id === 'layer' && !stageGuidesOn){
    stageGuidesOn = true;
    syncGuidesBtn();
    renderStageOverlay();
  }
}

function toggleStageGuides(){
  stageGuidesOn = !stageGuidesOn;
  syncGuidesBtn();
  renderStageOverlay();
}

function syncGuidesBtn(){
  const b = document.getElementById('guidesBtn');
  b.textContent = stageGuidesOn ? '图层拖拽框: 开' : '图层拖拽框: 关';
  b.classList.toggle('on', stageGuidesOn);
}

function cmd(c, extra, skipPoll){
  fetch('/api/command',{
    method:'POST',
    headers:{'Content-Type':'application/json'},
    body:JSON.stringify(Object.assign({cmd:c}, extra||{}))
  }).then(()=>{ if(!skipPoll) setTimeout(poll, 260); }).catch(()=>{});
}
function param(k, v){ cmd('set_param',{key:k,value:v}); }
function toggleMic(){ audioOn=!audioOn; cmd('audio_toggle',{enabled:audioOn}); }
function onToggleNr(){ audioNrOn=!audioNrOn; cmd('audio_nr',{enabled:audioNrOn}); }
function onPresetChange(pid){ studio.presetId=pid; cmd('preset',{presetId:pid}); }
function pickLens(slot){ studio.lensSlot=slot; cmd('lens',{slot}); syncControlsFromState(); }
function onToggleMirror(){ studio.mirror=!studio.mirror; cmd('mirror',{}); syncControlsFromState(); }
function onRotate90(){ studio.rotateStep=((studio.rotateStep||0)+1)%4; cmd('rotate',{}); syncControlsFromState(); }
function onToggleFreeze(){ studio.isFrozen=!studio.isFrozen; cmd('freeze',{}); syncControlsFromState(); }
function pickBg(m){ studio.bgMode=m; param('bgMode',m); syncControlsFromState(); }
function pickHair(id){ studio.hairColorId=id; param('hairColorId',id); syncControlsFromState(); }
function pickOutlineColor(i){ studio.bgOutlineColorIdx=i; param('bgOutlineColorIdx',i); syncControlsFromState(); }
function pickEffect(id){ studio.effectId=id; param('effectId',id); syncControlsFromState(); }
function pickEmojiFace(i){ studio.emojiFaceIdx=i; studio.effectId=2; param('emojiFaceIdx',i); syncControlsFromState(); }
function pickLut(id){ studio.lutPreset=id; studio.activeLutAssetId=''; param('lutPreset',id); syncControlsFromState(); }
function pickLutAsset(id){ studio.lutPreset=-1; studio.activeLutAssetId=id; cmd('lut_asset',{lutAssetId:id}); syncControlsFromState(); }
function pickScene(sid){ studio.activeSceneId=sid; cmd('scene',{sceneId:sid}); syncControlsFromState(); }
function addCustom(kind){ cmd('add_custom_layer',{kind}); stageGuidesOn=true; syncGuidesBtn(); }

function saveSceneFromWeb(){
  const inp = document.getElementById('newSceneName');
  const name = (inp.value||'').trim();
  cmd('save_custom_scene',{name});
  inp.value = '';
  showToast('已保存当前为自定义场景');
}

function copyObs(path, label){
  const u = location.origin + path;
  if(navigator.clipboard && navigator.clipboard.writeText){
    navigator.clipboard.writeText(u).then(()=>showToast(`已复制 ${label}：${u}`)).catch(()=>prompt(label+'地址：', u));
  } else {
    prompt(label+'地址：', u);
  }
}

async function uploadCube(inp){
  if(!inp.files||!inp.files[0])return;
  const txt = await inp.files[0].text();
  const r = await fetch('/api/lut',{method:'POST',body:txt}).then(x=>x.json()).catch(()=>({ok:false}));
  showToast(r.ok ? ('已应用 3D LUT：' + r.title) : '解析 .cube 文件失败');
  setTimeout(poll, 350);
}

// ===== Zero-Dependency Dual-Engine Live Preview: WebCodecs (SecureContext) + Fixed MSE fMP4 (LAN HTTP) =====
const u32b = v => new Uint8Array([(v>>>24)&255,(v>>>16)&255,(v>>>8)&255,v&255]);
const hex2 = b => b.toString(16).padStart(2,'0');
function sameBytes(a,b){
  if(!a||!b||a.length!==b.length) return false;
  for(let i=0;i<a.length;i++) if(a[i]!==b[i]) return false;
  return true;
}
function buildAvcC(sps,pps){
  const a=new Uint8Array(11+sps.length+pps.length);
  a[0]=1;a[1]=sps[1];a[2]=sps[2];a[3]=sps[3];a[4]=0xff;a[5]=0xe1;
  a[6]=(sps.length>>8)&255;a[7]=sps.length&255;a.set(sps,8);
  let o=8+sps.length;a[o++]=1;a[o++]=(pps.length>>8)&255;a[o++]=pps.length&255;a.set(pps,o);
  return a;
}
function mp4Box(type,...parts){
  let len=8; parts.forEach(p=>len+=p.length);
  const out=new Uint8Array(len); out.set(u32b(len),0);
  for(let i=0;i<4;i++) out[4+i]=type.charCodeAt(i);
  let off=8; parts.forEach(p=>{out.set(p,off);off+=p.length;});
  return out;
}
function buildInitSegment(sps,pps,w,h){
  const avcc=buildAvcC(sps,pps);
  const ftyp=mp4Box('ftyp',new Uint8Array([0x69,0x73,0x6f,0x6d,0,0,0,1,0x69,0x73,0x6f,0x6d,0x61,0x76,0x63,0x31]));
  const mvhd=mp4Box('mvhd',new Uint8Array([0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x03,0xe8,0,0,0,0,0,1,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x40,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,2]));
  const tkhd=new Uint8Array(84); tkhd[3]=7; tkhd[15]=1;
  tkhd[41]=1; tkhd[57]=1; tkhd[72]=0x40; // Fixed 16.16 unity matrix 0x00010000
  tkhd[76]=(w>>8)&255; tkhd[77]=w&255; tkhd[80]=(h>>8)&255; tkhd[81]=h&255;
  const mdhd=mp4Box('mdhd',new Uint8Array([0,0,0,0,0,0,0,0,0,0,0,0,0,1,0x5f,0x90,0,0,0,0,0x55,0xc4,0,0]));
  const hdlr=mp4Box('hdlr',new Uint8Array([0,0,0,0,0,0,0,0,0x76,0x69,0x64,0x65,0,0,0,0,0,0,0,0,0,0,0,0,0x56,0x69,0x64,0x00]));
  const vmhd=mp4Box('vmhd',new Uint8Array([0,0,0,1,0,0,0,0,0,0,0,0]));
  const dinf=mp4Box('dinf',mp4Box('dref',new Uint8Array([0,0,0,0,0,0,0,1]),mp4Box('url ',new Uint8Array([0,0,0,1]))));
  const avc1H=new Uint8Array(78); avc1H[7]=1; avc1H[24]=(w>>8)&255; avc1H[25]=w&255; avc1H[26]=(h>>8)&255; avc1H[27]=h&255;
  avc1H[29]=0x48; avc1H[33]=0x48; avc1H[41]=1; avc1H[75]=0x18; avc1H[76]=0xff; avc1H[77]=0xff;
  const stsd=mp4Box('stsd',new Uint8Array([0,0,0,0,0,0,0,1]),mp4Box('avc1',avc1H,mp4Box('avcC',avcc)));
  const empty4=new Uint8Array(8);
  const stbl=mp4Box('stbl',stsd,mp4Box('stts',empty4),mp4Box('stsc',empty4),mp4Box('stsz',new Uint8Array(12)),mp4Box('stco',empty4));
  const trak=mp4Box('trak',mp4Box('tkhd',tkhd),mp4Box('mdia',mdhd,hdlr,mp4Box('minf',vmhd,dinf,stbl)));
  const mvex=mp4Box('mvex',mp4Box('trex',new Uint8Array([0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0])));
  const moov=mp4Box('moov',mvhd,trak,mvex);
  const out=new Uint8Array(ftyp.length+moov.length); out.set(ftyp,0); out.set(moov,ftyp.length); return out;
}
function buildFragment(seq,dts,dur,nalus,isKey){
  let payloadLen=0; nalus.forEach(n=>payloadLen+=4+n.length);
  const mdatBody=new Uint8Array(payloadLen); let off=0;
  nalus.forEach(n=>{mdatBody.set(u32b(n.length),off); mdatBody.set(n,off+4); off+=4+n.length;});
  const mfhd=mp4Box('mfhd',new Uint8Array([0,0,0,0,...u32b(seq)]));
  const tfhd=mp4Box('tfhd',new Uint8Array([0,0x02,0,0,...u32b(1)]));
  const tfdt=mp4Box('tfdt',new Uint8Array([0,0,0,0,...u32b(dts>>>0)]));
  const flags=isKey?0x02000000:0x01010000;
  // trun with flags 0x000701: data_offset(0x01) + duration(0x100) + size(0x200) + flags(0x400)
  const trun=new Uint8Array(24);
  trun[2]=0x07; trun[3]=0x01;
  trun.set(u32b(1),4);
  trun.set(u32b(dur),12);
  trun.set(u32b(payloadLen),16);
  trun.set(u32b(flags),20);
  const moof=mp4Box('moof',mfhd,mp4Box('traf',tfhd,tfdt,mp4Box('trun',trun)));
  new DataView(moof.buffer).setUint32(moof.length-16, moof.length+8);
  const mdat=mp4Box('mdat',mdatBody);
  const seg=new Uint8Array(moof.length+mdat.length); seg.set(moof,0); seg.set(mdat,moof.length); return seg;
}

async function runStudioWebCodecs(signal){
  const cv=document.getElementById('liveCv'), vid=document.getElementById('liveVid');
  const ctx=cv.getContext('2d',{alpha:false,desynchronized:true});
  const stEl=document.getElementById('previewState'), badge=document.getElementById('engineBadge');
  cv.style.display='block'; vid.style.display='none';
  badge.textContent='WebCodecs 硬件直解';
  stEl.textContent='正在连接超低延迟流…';
  let dec=null, sps=null, pps=null, cfgSps=null, cfgPps=null, configured=false, waitKey=true, ts=0, frames=0;
  const openDec=(s,p)=>{
    if(dec){ try{dec.close();}catch(_e){} }
    const codec=`avc1.${hex2(s[1])}${hex2(s[2])}${hex2(s[3])}`;
    dec=new VideoDecoder({
      output(frame){
        if(cv.width!==frame.displayWidth||cv.height!==frame.displayHeight){
          cv.width=frame.displayWidth; cv.height=frame.displayHeight;
          streamW=frame.displayWidth; streamH=frame.displayHeight;
          requestAnimationFrame(renderStageOverlay);
        }
        ctx.drawImage(frame,0,0);
        frame.close();
        if(++frames===1) stEl.textContent='实时画面已连接';
      },
      error(){ configured=false; waitKey=true; }
    });
    dec.configure({codec, description:buildAvcC(s,p), optimizeForLatency:true, hardwareAcceleration:'prefer-hardware'});
    cfgSps=new Uint8Array(s); cfgPps=new Uint8Array(p);
    configured=true; waitKey=true;
  };
  try{
    const resp=await fetch('/live.h264',{signal,cache:'no-store'});
    const reader=resp.body.getReader();
    let buf=new Uint8Array(0);
    while(true){
      const {done,value}=await reader.read();
      if(done)break;
      const next=new Uint8Array(buf.length+value.length);
      next.set(buf,0); next.set(value,buf.length); buf=next;
      const starts=[];
      for(let i=0;i<buf.length-4;i++){
        if(buf[i]===0&&buf[i+1]===0&&(buf[i+2]===1||(buf[i+2]===0&&buf[i+3]===1))){
          starts.push({pos:i,len:buf[i+2]===1?3:4}); i+=2;
        }
      }
      if(starts.length<2)continue;
      for(let k=0;k<starts.length-1;k++){
        const nal=buf.subarray(starts[k].pos+starts[k].len, starts[k+1].pos);
        if(!nal.length)continue;
        const nt=nal[0]&0x1f;
        if(nt===7){ sps=new Uint8Array(nal); }
        else if(nt===8){ pps=new Uint8Array(nal); }
        else if(nt===5||nt===1){
          if(sps&&pps&&(!configured||!sameBytes(sps,cfgSps)||!sameBytes(pps,cfgPps))){
            if(nt===5) openDec(sps,pps);
          }
          if(!configured)continue;
          if(waitKey && nt!==5)continue;
          if(dec.decodeQueueSize>4 && nt!==5){ waitKey=true; continue; }
          waitKey=false;
          const sample=new Uint8Array(4+nal.length);
          sample.set(u32b(nal.length),0); sample.set(nal,4);
          dec.decode(new EncodedVideoChunk({type:nt===5?'key':'delta', timestamp:ts, data:sample}));
          ts+=33333;
        }
      }
      buf=buf.slice(starts[starts.length-1].pos);
    }
  } finally {
    if(dec){ try{dec.close();}catch(_e){} }
  }
}

async function runStudioMse(signal){
  const cv=document.getElementById('liveCv'), vid=document.getElementById('liveVid');
  const stEl=document.getElementById('previewState'), badge=document.getElementById('engineBadge');
  if(!window.MediaSource){ stEl.textContent='浏览器不支持实时预览（OBS 推流正常）'; return; }
  cv.style.display='none'; vid.style.display='block';
  badge.textContent='MSE fMP4 硬解';
  stEl.textContent='正在连接实时画面…';
  const ms=new MediaSource();
  const url=URL.createObjectURL(ms);
  vid.src=url;
  vid.onresize = ()=>renderStageOverlay();
  await new Promise(r=>ms.addEventListener('sourceopen',r,{once:true}));
  let sb=null, queue=[], initSent=false, sps=null, pps=null, cfgSps=null, cfgPps=null, seq=1, dts=0, frames=0;
  function pump(){
    if(!sb||sb.updating||queue.length===0)return;
    try{
      if(vid.buffered.length>0){
        const start=vid.buffered.start(0), end=vid.buffered.end(vid.buffered.length-1);
        if(end - start > 12){
          sb.remove(start, end - 3);
          return;
        }
      }
      sb.appendBuffer(queue.shift());
      if(vid.buffered.length>0){
        const end=vid.buffered.end(vid.buffered.length-1);
        if(end - vid.currentTime > 0.14) vid.currentTime = Math.max(0, end - 0.02);
      }
      if(vid.paused) vid.play().catch(()=>{});
    }catch(_e){}
  }
  try{
    const resp=await fetch('/live.h264',{signal,cache:'no-store'});
    const reader=resp.body.getReader();
    let buf=new Uint8Array(0);
    while(true){
      const {done,value}=await reader.read();
      if(done)break;
      const next=new Uint8Array(buf.length+value.length);
      next.set(buf,0); next.set(value,buf.length); buf=next;
      const starts=[];
      for(let i=0;i<buf.length-4;i++){
        if(buf[i]===0&&buf[i+1]===0&&(buf[i+2]===1||(buf[i+2]===0&&buf[i+3]===1))){
          starts.push({pos:i,len:buf[i+2]===1?3:4}); i+=2;
        }
      }
      if(starts.length<2)continue;
      for(let k=0;k<starts.length-1;k++){
        const nal=buf.subarray(starts[k].pos+starts[k].len, starts[k+1].pos);
        if(!nal.length)continue;
        const nt=nal[0]&0x1f;
        if(nt===7){ sps=new Uint8Array(nal); }
        else if(nt===8){ pps=new Uint8Array(nal); }
        else if(nt===5||nt===1){
          if(initSent && sps && pps && nt===5 && (!sameBytes(sps,cfgSps)||!sameBytes(pps,cfgPps))){
            // Stream resolution changed: cleanly restart MSE pipeline
            throw new Error('SPS_CHANGED');
          }
          if(!initSent && sps && pps && nt===5){
            const mime=`video/mp4; codecs="avc1.${hex2(sps[1])}${hex2(sps[2])}${hex2(sps[3])}"`;
            if(!MediaSource.isTypeSupported(mime)){ stEl.textContent='浏览器不支持 '+mime; return; }
            sb=ms.addSourceBuffer(mime);
            sb.mode='segments';
            sb.addEventListener('updateend',pump);
            cfgSps=new Uint8Array(sps); cfgPps=new Uint8Array(pps);
            queue.push(buildInitSegment(sps,pps,streamW||1080,streamH||1920));
            initSent=true;
          }
          if(initSent){
            if(queue.length>6 && nt===5) queue.length=0;
            if(queue.length<10){
              queue.push(buildFragment(seq++,dts,3000,[nal],nt===5));
              dts+=3000;
              if(++frames===1){
                stEl.textContent='实时画面已连接';
                setTimeout(renderStageOverlay, 120);
              }
              pump();
            }
          }
        }
      }
      buf=buf.slice(starts[starts.length-1].pos);
    }
  } finally {
    URL.revokeObjectURL(url);
  }
}

async function startPreview(){
  if(previewAbort){ previewAbort.abort(); previewAbort=null; }
  const ab = new AbortController();
  previewAbort = ab;
  const stEl=document.getElementById('previewState');
  while(!ab.signal.aborted){
    try{
      if(typeof VideoDecoder === 'function'){
        await runStudioWebCodecs(ab.signal);
      } else {
        await runStudioMse(ab.signal);
      }
    }catch(e){
      if(ab.signal.aborted) break;
      if(e && e.message !== 'SPS_CHANGED'){
        stEl.textContent='正在重连实时画面…';
      }
    }
    if(!ab.signal.aborted) await new Promise(r=>setTimeout(r,450));
  }
}
function restartPreview(){ startPreview(); }

// ===== Layer Geometry & Interactive Mouse Drag Overlay =====
function getOverlayDims(){
  const w = studio.ovW || streamW || 1080;
  const h = studio.ovH || streamH || 1920;
  return { ovW: w, ovH: h, ui: Math.min(w, h) / 540 };
}

function computeLayerRectNorm(kind, custom){
  const {ovW, ovH, ui} = getOverlayDims();
  if(custom){
    const sc = Math.max(0.55, Math.min(2.2, custom.scale || 1)) * ui;
    if(custom.kind === 'sticker'){
      const side = Math.max(44 * (custom.scale||1) * ui, 68 * sc * 1.16 + 14 * ui);
      const wn = side / ovW, hn = side / ovH;
      return { x: custom.x - wn/2, y: custom.y - hn/2, w: wn, h: hn, center: true };
    }
    const pad = 12 * ui;
    const cw = Math.min(ovW - pad*2, 320 * sc), ch = 70 * sc;
    const cx = Math.min(ovW - cw - pad, Math.max(pad, custom.x * ovW));
    const cy = Math.min(ovH - ch - pad, Math.max(pad, custom.y * ovH));
    return { x: cx/ovW, y: cy/ovH, w: cw/ovW, h: ch/ovH, center: false };
  }
  if(kind === 'card'){
    const sc = Math.max(0.65, Math.min(1.5, studio.cardScale || 1)) * ui;
    const pad = 12 * ui;
    const cw = Math.min(ovW - pad*2, 376 * sc), ch = 80 * sc;
    const cx = Math.min(ovW - cw - pad, Math.max(pad, (studio.cardX||0.06) * ovW));
    const cy = Math.min(ovH - ch - pad, Math.max(pad, (studio.cardY||0.66) * ovH));
    return { x: cx/ovW, y: cy/ovH, w: cw/ovW, h: ch/ovH, center: false };
  }
  if(kind === 'sticker'){
    const sc = Math.max(0.55, Math.min(2.2, studio.stickerScale || 1)) * ui;
    const side = Math.max(44 * (studio.stickerScale||1) * ui, 68 * sc * 1.16 + 14 * ui);
    const wn = side / ovW, hn = side / ovH;
    return { x: (studio.stickerX||0.78) - wn/2, y: (studio.stickerY||0.16) - hn/2, w: wn, h: hn, center: true };
  }
  if(kind === 'logo'){
    const size = 80 * Math.max(0.5, Math.min(2.2, studio.logoScale || 1)) * ui;
    return { x: studio.logoX||0.06, y: studio.logoY||0.05, w: size/ovW, h: size/ovH, center: false };
  }
  if(kind === 'camera'){
    return { x: studio.camX||0, y: studio.camY||0, w: studio.camW||1, h: studio.camH||1, center: false };
  }
  return null;
}

function getActiveMediaRect(){
  const mon = document.getElementById('monitorBox');
  const cv = document.getElementById('liveCv');
  const vid = document.getElementById('liveVid');
  const el = (cv.style.display !== 'none' && cv.clientWidth > 0) ? cv : vid;
  const mr = mon.getBoundingClientRect();
  const er = el.getBoundingClientRect();
  if(er.width < 10 || er.height < 10) return null;
  return { left: er.left - mr.left, top: er.top - mr.top, width: er.width, height: er.height };
}

function renderStageOverlay(){
  const ov = document.getElementById('stageOverlay');
  if(!stageGuidesOn || dragState){
    if(!stageGuidesOn){
      ov.classList.remove('interactive');
      ov.innerHTML = '';
    }
    return;
  }
  const rect = getActiveMediaRect();
  if(!rect){ ov.innerHTML=''; return; }
  ov.classList.add('interactive');
  ov.style.left = rect.left + 'px';
  ov.style.top = rect.top + 'px';
  ov.style.width = rect.width + 'px';
  ov.style.height = rect.height + 'px';

  const items = [];
  if((studio.camW < 0.99 || studio.camH < 0.99) && studio.showCameraLayer !== false){
    items.push({ kind:'camera', id:'', label:'相机画面', rect:computeLayerRectNorm('camera'), anchorX:studio.camX||0, anchorY:studio.camY||0 });
  }
  if(studio.hasCustomLogo && studio.logoAssetReady){
    items.push({ kind:'logo', id:'', label:'Logo 水印', rect:computeLayerRectNorm('logo'), anchorX:studio.logoX||0.06, anchorY:studio.logoY||0.05 });
  }
  if(studio.showSpeakerCard){
    items.push({ kind:'card', id:'', label:'主讲人名片', rect:computeLayerRectNorm('card'), anchorX:studio.cardX||0.06, anchorY:studio.cardY||0.66 });
  }
  if(studio.showSticker){
    items.push({ kind:'sticker', id:'', label:'贴纸 '+(STICKERS[studio.stickerIdx||0]||'✨'), rect:computeLayerRectNorm('sticker'), anchorX:studio.stickerX||0.78, anchorY:studio.stickerY||0.16 });
  }
  const cl = Array.isArray(studio.customLayers) ? studio.customLayers : [];
  cl.forEach(l=>{
    if(!l.visible) return;
    items.push({
      kind: l.kind, id: l.id,
      label: l.kind==='sticker' ? ('贴纸 '+(STICKERS[l.emojiIdx||0]||'✨')) : (l.text||'自定义文字'),
      rect: computeLayerRectNorm(l.kind, l),
      anchorX: l.x, anchorY: l.y
    });
  });

  ov.innerHTML = '';
  const selCid = studio.selectedCustomLayerId || '';
  const selKind = studio.selectedLayer || 'card';
  items.forEach(it=>{
    if(!it.rect) return;
    const isSel = it.id ? (selCid === it.id) : (!selCid && selKind === it.kind);
    const box = document.createElement('div');
    box.className = 'hit-box' + (isSel ? ' sel' : '');
    box.style.left = (it.rect.x * rect.width) + 'px';
    box.style.top = (it.rect.y * rect.height) + 'px';
    box.style.width = Math.max(24, it.rect.w * rect.width) + 'px';
    box.style.height = Math.max(24, it.rect.h * rect.height) + 'px';
    if(isSel){
      const tag = document.createElement('span');
      tag.className = 'hit-tag';
      tag.textContent = it.label + ' · 拖拽移动';
      box.appendChild(tag);
    }
    box.addEventListener('pointerdown', ev=>startLayerDrag(ev, it, box, rect));
    ov.appendChild(box);
  });
}

function startLayerDrag(ev, item, boxEl, mediaRect){
  ev.preventDefault();
  ev.stopPropagation();
  boxEl.setPointerCapture(ev.pointerId);
  boxEl.classList.add('dragging', 'sel');

  if(item.id){
    studio.selectedCustomLayerId = item.id;
    cmd('select_layer', {id: item.id}, true);
  } else {
    studio.selectedCustomLayerId = '';
    studio.selectedLayer = item.kind;
    cmd('select_layer', {kind: item.kind}, true);
  }
  renderLayerListAndInspector();

  const startX = ev.clientX, startY = ev.clientY;
  const startLeftPx = parseFloat(boxEl.style.left) || 0;
  const startTopPx = parseFloat(boxEl.style.top) || 0;
  const boxW = parseFloat(boxEl.style.width) || 40;
  const boxH = parseFloat(boxEl.style.height) || 40;
  let lastSentAt = 0;
  let curAx = item.anchorX, curAy = item.anchorY;
  dragState = { item };

  const onMove = (me)=>{
    const dx = me.clientX - startX;
    const dy = me.clientY - startY;
    const nxPx = Math.max(0, Math.min(mediaRect.width - boxW, startLeftPx + dx));
    const nyPx = Math.max(0, Math.min(mediaRect.height - boxH, startTopPx + dy));
    boxEl.style.left = nxPx + 'px';
    boxEl.style.top = nyPx + 'px';
    if(item.rect.center){
      curAx = (nxPx + boxW / 2) / mediaRect.width;
      curAy = (nyPx + boxH / 2) / mediaRect.height;
    } else {
      curAx = nxPx / mediaRect.width;
      curAy = nyPx / mediaRect.height;
    }
    applyLocalLayerPos(item.id, item.kind, curAx, curAy);
    const now = Date.now();
    if(now - lastSentAt >= 65){
      lastSentAt = now;
      cmd('set_layer_pos', {id: item.id, kind: item.kind, x: +curAx.toFixed(4), y: +curAy.toFixed(4)}, true);
    }
  };
  const onUp = ()=>{
    boxEl.classList.remove('dragging');
    boxEl.removeEventListener('pointermove', onMove);
    boxEl.removeEventListener('pointerup', onUp);
    boxEl.removeEventListener('pointercancel', onUp);
    dragState = null;
    dragHoldTarget = { id: item.id, kind: item.kind, x: curAx, y: curAy };
    dragHoldUntil = Date.now() + 550;
    cmd('set_layer_pos', {id: item.id, kind: item.kind, x: +curAx.toFixed(4), y: +curAy.toFixed(4)});
    renderStageOverlay();
  };
  boxEl.addEventListener('pointermove', onMove);
  boxEl.addEventListener('pointerup', onUp);
  boxEl.addEventListener('pointercancel', onUp);
}

function applyLocalLayerPos(id, kind, x, y){
  if(id && Array.isArray(studio.customLayers)){
    const f = studio.customLayers.find(l=>l.id===id);
    if(f){ f.x = x; f.y = y; }
  } else if(kind==='card'){ studio.cardX=x; studio.cardY=y; }
  else if(kind==='sticker'){ studio.stickerX=x; studio.stickerY=y; }
  else if(kind==='logo'){ studio.logoX=x; studio.logoY=y; }
  else if(kind==='camera'){ studio.camX=x; studio.camY=y; }
}

// ===== Layer Stack & Dynamic Inspector Rendering =====
function selectLayerFromWeb(id, kind){
  if(id){
    studio.selectedCustomLayerId = id;
    cmd('select_layer', {id});
  } else {
    studio.selectedCustomLayerId = '';
    studio.selectedLayer = kind;
    cmd('select_layer', {kind});
  }
  renderLayerListAndInspector();
  renderStageOverlay();
}

function toggleFixedFromWeb(ev, kind){
  ev.stopPropagation();
  if(kind==='card'){ const on=!!(studio.showSpeakerCard||studio.showLiveBadge); studio.showSpeakerCard=!on; studio.showLiveBadge=!on; }
  else if(kind==='sticker'){ studio.showSticker=!studio.showSticker; }
  else if(kind==='logo'){ if(!studio.logoAssetReady){ showToast('请先在手机端导入 Logo 图片'); return; } studio.hasCustomLogo=!studio.hasCustomLogo; }
  else if(kind==='camera'){ studio.showCameraLayer=!(studio.showCameraLayer!==false); }
  else if(kind==='background'){ studio.showBackgroundLayer=!(studio.showBackgroundLayer!==false); }
  cmd('toggle_fixed_layer', {kind});
  renderLayerListAndInspector();
  renderStageOverlay();
}

function toggleCustomFromWeb(ev, id){
  ev.stopPropagation();
  const f=(studio.customLayers||[]).find(l=>l.id===id);
  if(f) f.visible=!f.visible;
  cmd('toggle_custom_layer', {id});
  renderLayerListAndInspector();
  renderStageOverlay();
}

function deleteCustomFromWeb(ev, id){
  ev.stopPropagation();
  studio.customLayers=(studio.customLayers||[]).filter(l=>l.id!==id);
  if(studio.selectedCustomLayerId===id) studio.selectedCustomLayerId='';
  cmd('delete_custom_layer', {id});
  renderLayerListAndInspector();
  renderStageOverlay();
}

function renderLayerListAndInspector(){
  const cl = Array.isArray(studio.customLayers) ? studio.customLayers : [];
  const selCid = studio.selectedCustomLayerId || '';
  const selKind = studio.selectedLayer || 'card';

  const cardVis = !!(studio.showSpeakerCard || studio.showLiveBadge);
  const stkVis = !!studio.showSticker;
  const logoVis = !!(studio.logoAssetReady && studio.hasCustomLogo);
  const camVis = studio.showCameraLayer !== false;
  const bgVis = studio.showBackgroundLayer !== false;

  const listFp = JSON.stringify({
    selCid, selKind, cardVis, stkVis, logoVis, logoReady:!!studio.logoAssetReady, camVis, bgVis,
    spk: studio.speakerName||'', stkIdx: studio.stickerIdx||0,
    cl: cl.map(l=>[l.id, l.kind, !!l.visible, l.text, l.emojiIdx])
  });

  if(listFp !== lastLayerListFp){
    lastLayerListFp = listFp;
    let html = '';
    for(let i = cl.length - 1; i >= 0; i--){
      const l = cl[i];
      const isSel = selCid === l.id;
      const ic = l.kind === 'sticker' ? (STICKERS[l.emojiIdx||0]||'✨') : 'T';
      const title = l.kind === 'sticker' ? '自定义贴纸' : (l.text || '自定义文字');
      const sub = l.kind === 'sticker' ? '可在画面上拖拽移动' : (l.subtext || '文字卡片 · 可拖拽');
      html += `<div class="layer-row ${isSel?'sel':''}" onclick="selectLayerFromWeb('${escHtml(l.id)}','')">
        <div class="layer-ic">${ic}</div>
        <div class="layer-meta"><div class="layer-name">${escHtml(title)}</div><div class="layer-sub">${escHtml(sub)}</div></div>
        <button class="icon-btn ${l.visible?'on':'off'}" title="显示/隐藏" onclick="toggleCustomFromWeb(event,'${escHtml(l.id)}')">${l.visible?EYE_ON_SVG:EYE_OFF_SVG}</button>
        <button class="icon-btn del" title="删除图层" onclick="deleteCustomFromWeb(event,'${escHtml(l.id)}')">${TRASH_SVG}</button>
      </div>`;
    }
    const fixedRows = [
      {kind:'card', ic:'Aa', name:'名片与 LIVE 标', sub:studio.speakerName||'主讲人名片', vis:cardVis, can:true},
      {kind:'sticker', ic:STICKERS[studio.stickerIdx||0]||'✨', name:'贴纸', sub:'画布自由贴纸', vis:stkVis, can:true},
      {kind:'logo', ic:'◈', name:'Logo 水印', sub:studio.logoAssetReady?'已载入图片':'需先在手机端导入', vis:logoVis, can:!!studio.logoAssetReady},
      {kind:'camera', ic:'🎥', name:'相机画面', sub:`圆角 ${studio.cornerRadiusPx||0}px · 描边 ${studio.borderWidthPx||0}px`, vis:camVis, can:true},
      {kind:'background', ic:'▦', name:'画布背景', sub:(STUDIO_BGS[studio.studioBgIdx||0]||STUDIO_BGS[0]).name, vis:bgVis, can:true}
    ];
    fixedRows.forEach(r=>{
      const isSel = !selCid && selKind === r.kind;
      html += `<div class="layer-row ${isSel?'sel':''}" onclick="selectLayerFromWeb('','${r.kind}')">
        <div class="layer-ic">${r.ic}</div>
        <div class="layer-meta"><div class="layer-name">${r.name}</div><div class="layer-sub">${escHtml(r.sub)}</div></div>
        <button class="icon-btn ${r.vis?'on':'off'}" style="${r.can?'':'opacity:.35'}" title="显示/隐藏" onclick="toggleFixedFromWeb(event,'${r.kind}')">${r.vis?EYE_ON_SVG:EYE_OFF_SVG}</button>
      </div>`;
    });
    document.getElementById('layerList').innerHTML = html;
  }

  // Dynamic Inspector (rebuild DOM ONLY when selected layer identity/kind changes so inputs keep focus!)
  const customSel = selCid ? cl.find(l=>l.id===selCid) : null;
  const inspKey = customSel ? ('c:' + customSel.id + ':' + customSel.kind) : ('f:' + selKind);
  const insp = document.getElementById('layerInspector');

  if(inspKey !== lastInspectorKey){
    lastInspectorKey = inspKey;
    if(customSel && customSel.kind === 'text'){
      insp.innerHTML = `
        <div class="lbl"><b>编辑自定义文字</b><button class="btn sm danger" onclick="deleteCustomFromWeb(event,'${escHtml(customSel.id)}')">删除</button></div>
        <input id="inpCText" class="txt" placeholder="主标题文字" oninput="pushCustomText('${escHtml(customSel.id)}')" />
        <input id="inpCSub" class="txt" placeholder="副标题（选填）" oninput="pushCustomText('${escHtml(customSel.id)}')" />
        <div class="lbl"><span>主题强调色</span></div>
        <div class="swatches" id="cTextSwatches">${ACCENTS.map((c,i)=>`<button class="swatch" data-c-acc="${i}" style="background:${c}" onclick="setCustomAccent('${escHtml(customSel.id)}',${i})"></button>`).join('')}</div>
        <div class="lbl"><span>缩放大小</span><span class="val" id="vCScale">1.0×</span></div>
        <input id="rCScale" type="range" min="0.55" max="2.2" step="0.05" value="1" oninput="vCScale.textContent=Number(this.value).toFixed(2)+'×';setCustomScale('${escHtml(customSel.id)}',+this.value)" />`;
    } else if(customSel && customSel.kind === 'sticker'){
      insp.innerHTML = `
        <div class="lbl"><b>编辑自定义贴纸</b><button class="btn sm danger" onclick="deleteCustomFromWeb(event,'${escHtml(customSel.id)}')">删除</button></div>
        <div class="grid4" id="cStkGrid">${STICKERS.map((e,i)=>`<button class="emoji-btn" data-c-stk="${i}" onclick="setCustomSticker('${escHtml(customSel.id)}',${i})">${e}</button>`).join('')}</div>
        <div class="lbl"><span>贴纸大小</span><span class="val" id="vCScale">1.0×</span></div>
        <input id="rCScale" type="range" min="0.55" max="2.2" step="0.05" value="1" oninput="vCScale.textContent=Number(this.value).toFixed(2)+'×';setCustomScale('${escHtml(customSel.id)}',+this.value)" />`;
    } else if(selKind === 'card'){
      insp.innerHTML = `
        <div class="lbl"><b>名片与 LIVE 标属性</b></div>
        <div class="grid2">
          <button class="btn sm" id="btnShowCard" onclick="toggleSpeakerPart('card')">主讲人名片</button>
          <button class="btn sm" id="btnShowLive" onclick="toggleSpeakerPart('live')">LIVE 徽章</button>
        </div>
        <input id="inpSpkName" class="txt" placeholder="主讲人名称" oninput="pushSpeakerText()" />
        <input id="inpSpkTitle" class="txt" placeholder="副标题 / 身份介绍" oninput="pushSpeakerText()" />
        <div class="lbl"><span>名片色条</span></div>
        <div class="swatches" id="cardSwatches">${ACCENTS.map((c,i)=>`<button class="swatch" data-card-acc="${i}" style="background:${c}" onclick="setCardAccent(${i})"></button>`).join('')}</div>
        <div class="lbl"><span>名片缩放</span><span class="val" id="vCardScale">1.0×</span></div>
        <input id="rCardScale" type="range" min="0.65" max="1.5" step="0.05" value="1" oninput="vCardScale.textContent=Number(this.value).toFixed(2)+'×';cmd('update_speaker',{scale:+this.value})" />`;
    } else if(selKind === 'sticker'){
      insp.innerHTML = `
        <div class="lbl"><b>内置贴纸属性</b><button class="btn sm" id="btnShowStk" onclick="toggleFixedFromWeb(event,'sticker')">显示</button></div>
        <div class="grid4" id="fStkGrid">${STICKERS.map((e,i)=>`<button class="emoji-btn" data-f-stk="${i}" onclick="pickFixedSticker(${i})">${e}</button>`).join('')}</div>
        <div class="lbl"><span>贴纸大小</span><span class="val" id="vStkScale">1.0×</span></div>
        <input id="rStkScale" type="range" min="0.55" max="2.2" step="0.05" value="1" oninput="vStkScale.textContent=Number(this.value).toFixed(2)+'×';cmd('update_sticker',{scale:+this.value,show:true})" />`;
    } else if(selKind === 'logo'){
      insp.innerHTML = `
        <div class="lbl"><b>Logo 水印属性</b><span class="val" id="vLogoStatus"></span></div>
        <div class="lbl"><span>缩放大小</span><span class="val" id="vLogoScale">1.0×</span></div>
        <input id="rLogoScale" type="range" min="0.5" max="2.2" step="0.05" value="1" oninput="vLogoScale.textContent=Number(this.value).toFixed(2)+'×';cmd('update_logo',{scale:+this.value})" />
        <div class="lbl"><span>不透明度</span><span class="val" id="vLogoOp">95%</span></div>
        <input id="rLogoOp" type="range" min="15" max="100" value="95" oninput="vLogoOp.textContent=this.value+'%';cmd('update_logo',{opacity:+this.value})" />`;
    } else if(selKind === 'camera'){
      insp.innerHTML = `
        <div class="lbl"><b>相机画框与布局</b></div>
        <div class="grid3">
          <button class="btn sm" id="btnLayFull" onclick="cmd('cam_layout',{value:'full'})">满屏</button>
          <button class="btn sm" id="btnLayFrame" onclick="cmd('cam_layout',{value:'frame'})">播客画框</button>
          <button class="btn sm" id="btnLayPip" onclick="cmd('cam_layout',{value:'pip'})">右下画中画</button>
        </div>
        <div class="lbl"><span>画面圆角</span><span class="val" id="vRad">0px</span></div>
        <input id="rRad" type="range" min="0" max="72" value="0" oninput="vRad.textContent=this.value+'px';param('cornerRadiusPx',+this.value)" />
        <div class="lbl"><span>边框描边</span><span class="val" id="vBdr">0px</span></div>
        <input id="rBdr" type="range" min="0" max="14" value="0" oninput="vBdr.textContent=this.value+'px';param('borderWidthPx',+this.value)" />
        <div class="lbl"><span>边框颜色</span></div>
        <div class="swatches" id="bdrSwatches">${ACCENTS.map((c,i)=>`<button class="swatch" data-bdr-col="${i}" style="background:${c}" onclick="param('borderColorIdx',${i})"></button>`).join('')}</div>
        <div class="lbl"><span>画面不透明度</span><span class="val" id="vCamOp">100%</span></div>
        <input id="rCamOp" type="range" min="20" max="100" value="100" oninput="vCamOp.textContent=this.value+'%';param('camOpacityPct',+this.value)" />`;
    } else {
      insp.innerHTML = `
        <div class="lbl"><b>画布背景样式</b></div>
        <div class="grid3">
          <button class="btn sm" data-bgstyle="0" onclick="param('canvasBgStyle',0)">暗调模糊</button>
          <button class="btn sm" data-bgstyle="1" onclick="param('canvasBgStyle',1)">棚拍渐变</button>
          <button class="btn sm" data-bgstyle="3" onclick="param('canvasBgStyle',3)">标准绿幕</button>
        </div>
        <div class="lbl"><span>棚拍底色方案</span></div>
        <div class="grid3" id="studioBgGrid">${STUDIO_BGS.map((b,i)=>`<button class="bg-chip" data-sbg="${i}" style="background:linear-gradient(135deg,${b.a},${b.b})" onclick="pickStudioBg(${i})">${b.name}</button>`).join('')}</div>`;
    }
    insp.querySelectorAll('input[type=range]').forEach(bindRangeDragFlag);
  }

  // Sync inspector control values in place (never clobbering focused inputs or dragged sliders!)
  if(customSel && customSel.kind === 'text'){
    setInputVal('inpCText', customSel.text||'');
    setInputVal('inpCSub', customSel.subtext||'');
    setRangeVal('rCScale', customSel.scale||1, 'vCScale', v=>Number(v).toFixed(2)+'×');
    insp.querySelectorAll('[data-c-acc]').forEach(b=>b.classList.toggle('on', +b.dataset.cAcc === (customSel.accentIdx||0)));
  } else if(customSel && customSel.kind === 'sticker'){
    setRangeVal('rCScale', customSel.scale||1, 'vCScale', v=>Number(v).toFixed(2)+'×');
    insp.querySelectorAll('[data-c-stk]').forEach(b=>b.classList.toggle('on', +b.dataset.cStk === (customSel.emojiIdx||0)));
  } else if(selKind === 'card'){
    toggleBtn('btnShowCard', !!studio.showSpeakerCard);
    toggleBtn('btnShowLive', !!studio.showLiveBadge);
    setInputVal('inpSpkName', studio.speakerName||'');
    setInputVal('inpSpkTitle', studio.speakerTitle||'');
    setRangeVal('rCardScale', studio.cardScale||1, 'vCardScale', v=>Number(v).toFixed(2)+'×');
    insp.querySelectorAll('[data-card-acc]').forEach(b=>b.classList.toggle('on', +b.dataset.cardAcc === (studio.cardAccentIdx||0)));
  } else if(selKind === 'sticker'){
    const bs = document.getElementById('btnShowStk');
    if(bs){ bs.textContent = studio.showSticker?'已显示':'已隐藏'; bs.classList.toggle('on', !!studio.showSticker); }
    setRangeVal('rStkScale', studio.stickerScale||1, 'vStkScale', v=>Number(v).toFixed(2)+'×');
    insp.querySelectorAll('[data-f-stk]').forEach(b=>b.classList.toggle('on', +b.dataset.fStk === (studio.stickerIdx||0)));
  } else if(selKind === 'logo'){
    const ls = document.getElementById('vLogoStatus');
    if(ls) ls.textContent = studio.logoAssetReady ? (studio.hasCustomLogo?'显示中':'已隐藏') : '未导入';
    setRangeVal('rLogoScale', studio.logoScale||1, 'vLogoScale', v=>Number(v).toFixed(2)+'×');
    setRangeVal('rLogoOp', studio.logoOpacityPct||95, 'vLogoOp', v=>Math.round(v)+'%');
  } else if(selKind === 'camera'){
    const cw = studio.camW||1;
    toggleBtn('btnLayFull', cw >= 0.99);
    toggleBtn('btnLayFrame', cw < 0.99 && cw > 0.75);
    toggleBtn('btnLayPip', cw <= 0.75);
    setRangeVal('rRad', studio.cornerRadiusPx||0, 'vRad', v=>Math.round(v)+'px');
    setRangeVal('rBdr', studio.borderWidthPx||0, 'vBdr', v=>Math.round(v)+'px');
    setRangeVal('rCamOp', studio.camOpacityPct||100, 'vCamOp', v=>Math.round(v)+'%');
    insp.querySelectorAll('[data-bdr-col]').forEach(b=>b.classList.toggle('on', +b.dataset.bdrCol === (studio.borderColorIdx||0)));
  } else {
    insp.querySelectorAll('[data-bgstyle]').forEach(b=>b.classList.toggle('on', +b.dataset.bgstyle === (studio.canvasBgStyle??1)));
    insp.querySelectorAll('[data-sbg]').forEach(b=>b.classList.toggle('on', +b.dataset.sbg === (studio.studioBgIdx||0)));
  }
}

let textPushTimer = null;
function pushCustomText(id){
  const t = (document.getElementById('inpCText')||{}).value ?? '';
  const s = (document.getElementById('inpCSub')||{}).value ?? '';
  const f = (studio.customLayers||[]).find(l=>l.id===id);
  if(f){ f.text=t; f.subtext=s; }
  clearTimeout(textPushTimer);
  textPushTimer = setTimeout(()=>cmd('update_custom_layer',{id, text:t, subtext:s}), 180);
}
function setCustomAccent(id, i){
  const f=(studio.customLayers||[]).find(l=>l.id===id); if(f) f.accentIdx=i;
  cmd('update_custom_layer',{id, accentIdx:i}); renderLayerListAndInspector();
}
function setCustomSticker(id, i){
  const f=(studio.customLayers||[]).find(l=>l.id===id); if(f) f.emojiIdx=i;
  cmd('update_custom_layer',{id, emojiIdx:i}); renderLayerListAndInspector();
}
function setCustomScale(id, sc){
  const f=(studio.customLayers||[]).find(l=>l.id===id); if(f) f.scale=sc;
  cmd('update_custom_layer',{id, scale:sc}); renderStageOverlay();
}
function toggleSpeakerPart(which){
  if(which==='card'){ studio.showSpeakerCard=!studio.showSpeakerCard; cmd('update_speaker',{showCard:studio.showSpeakerCard}); }
  else { studio.showLiveBadge=!studio.showLiveBadge; cmd('update_speaker',{showLive:studio.showLiveBadge}); }
  renderLayerListAndInspector(); renderStageOverlay();
}
function pushSpeakerText(){
  const n = (document.getElementById('inpSpkName')||{}).value ?? '';
  const t = (document.getElementById('inpSpkTitle')||{}).value ?? '';
  studio.speakerName=n; studio.speakerTitle=t;
  clearTimeout(textPushTimer);
  textPushTimer = setTimeout(()=>cmd('update_speaker',{name:n, title:t}), 180);
}
function setCardAccent(i){ studio.cardAccentIdx=i; cmd('update_speaker',{accentIdx:i}); renderLayerListAndInspector(); }
function pickFixedSticker(i){ studio.stickerIdx=i; studio.showSticker=true; cmd('update_sticker',{idx:i,show:true}); renderLayerListAndInspector(); renderStageOverlay(); }
function pickStudioBg(i){ studio.studioBgIdx=i; studio.canvasBgStyle=1; param('studioBgIdx',i); param('canvasBgStyle',1); renderLayerListAndInspector(); }

function toggleBtn(id, on){
  const el = document.getElementById(id);
  if(el) el.classList.toggle('on', !!on);
}
function setInputVal(id, val){
  const el = document.getElementById(id);
  if(el && document.activeElement !== el && el.value !== val) el.value = val;
}
function setRangeVal(id, val, lblId, fmt){
  const el = document.getElementById(id);
  if(!el || el.dataset.dragging === '1') return;
  el.value = val;
  if(lblId){
    const l = document.getElementById(lblId);
    if(l) l.textContent = fmt(val);
  }
}

function syncControlsFromState(){
  const ps = document.getElementById('presetSel');
  if(ps && studio.presetId && document.activeElement !== ps) ps.value = studio.presetId;

  // Framing & Lens
  document.querySelectorAll('[data-lens]').forEach(b=>b.classList.toggle('on', b.dataset.lens === studio.lensSlot));
  toggleBtn('mirrorBtn', !!studio.mirror);
  const rot = (studio.rotateStep || 0) * 90;
  const rb = document.getElementById('rotateBtn');
  if(rb){ rb.textContent = rot ? (`旋转 ${rot}°`) : '旋转 0°'; rb.classList.toggle('on', rot > 0); }
  const fb = document.getElementById('freezeBtn');
  if(fb){ fb.textContent = studio.isFrozen ? '已定格 (点击恢复)' : '定格画面'; fb.classList.toggle('warn-on', !!studio.isFrozen); }
  setRangeVal('rZoom', studio.zoomRatio || 1, 'vZoom', v=>Number(v).toFixed(1)+'×');
  setRangeVal('rGain', studio.audioGainPct ?? 100, 'vGain', v=>Math.round(v)+'%');
  audioNrOn = !!studio.audioNoiseReduction;
  const nrb = document.getElementById('nrBtn');
  if(nrb){ nrb.textContent = audioNrOn ? '降噪: 开' : '降噪: 关'; nrb.classList.toggle('on', audioNrOn); }

  // Portrait & FX
  document.querySelectorAll('[data-bg]').forEach(b=>b.classList.toggle('on', +b.dataset.bg === (studio.bgMode || 0)));
  setRangeVal('rOutline', studio.bgOutlinePct || 0, 'vOutline', v=>Math.round(v)+'%');
  document.querySelectorAll('[data-outline-color]').forEach(b=>b.classList.toggle('on', +b.dataset.outlineColor === (studio.bgOutlineColorIdx || 0)));
  setRangeVal('rSpot', studio.spotlightPct || 0, 'vSpot', v=>Math.round(v)+'%');
  const hId = studio.hairColorId || 0;
  document.querySelectorAll('[data-hair]').forEach(b=>b.classList.toggle('on', +b.dataset.hair === hId));
  const han = document.getElementById('hairActiveName');
  if(han) han.textContent = (HAIR_COLORS[hId] || HAIR_COLORS[0]).name;
  setRangeVal('rHair', studio.hairIntensityPct ?? 82, 'vHair', v=>Math.round(v)+'%');
  setRangeVal('rRet', studio.retouchPct || 0, 'vRet', v=>Math.round(v)+'%');
  setRangeVal('rWhiten', studio.beautyWhitenPct || 0, 'vWhiten', v=>Math.round(v)+'%');
  setRangeVal('rSlim', studio.beautySlimPct || 0, 'vSlim', v=>Math.round(v)+'%');
  setRangeVal('rEye', studio.beautyEyePct || 0, 'vEye', v=>Math.round(v)+'%');
  document.querySelectorAll('[data-effect]').forEach(b=>b.classList.toggle('on', +b.dataset.effect === (studio.effectId || 0)));
  const efr = document.getElementById('emojiFaceRow');
  if(efr){
    efr.style.display = (studio.effectId === 2) ? 'grid' : 'none';
    efr.querySelectorAll('[data-emoji-face]').forEach(b=>b.classList.toggle('on', +b.dataset.emojiFace === (studio.emojiFaceIdx || 0)));
  }

  // Color & LUT
  const isCustomLut = (studio.lutPreset ?? 0) < 0;
  document.querySelectorAll('[data-lut]').forEach(b=>b.classList.toggle('on', !isCustomLut && +b.dataset.lut === (studio.lutPreset || 0)));
  document.querySelectorAll('[data-lut-asset]').forEach(b=>b.classList.toggle('on', isCustomLut && b.dataset.lutAsset === studio.activeLutAssetId));
  const lutNames = ['原片','Pop','Warm','Cool','Sunset','Cinema','Quiet','B&W','Green+'];
  const lan = document.getElementById('lutActiveName');
  if(lan) lan.textContent = isCustomLut ? (studio.customLutTitle || '自定义 .cube') : (lutNames[studio.lutPreset||0] || '原片');
  setRangeVal('rLut', studio.lutIntensityPct ?? 85, 'vLut', v=>Math.round(v)+'%');
  setRangeVal('rExp', studio.exposureEv || 0, 'vExp', v=>Number(v).toFixed(1));
  setRangeVal('rWb', studio.wbTempPct || 0, 'vWb', v=>Math.round(v));
  setRangeVal('rTint', studio.wbTintPct || 0, 'vTint', v=>Math.round(v));
  setRangeVal('rSat', studio.saturationPct ?? 100, 'vSat', v=>Math.round(v)+'%');
  setRangeVal('rCon', studio.contrastPct ?? 100, 'vCon', v=>Math.round(v)+'%');
  setRangeVal('rSharp', studio.sharpnessPct ?? 10, 'vSharp', v=>Math.round(v)+'%');

  // Scenes
  document.querySelectorAll('[data-scene]').forEach(b=>b.classList.toggle('on', b.dataset.scene === (studio.activeSceneId || 'blank')));
  const cScenes = Array.isArray(studio.customScenes) ? studio.customScenes : [];
  const csFp = JSON.stringify({ list: cScenes, active: studio.activeSceneId });
  if(csFp !== lastCustomScenesFp){
    lastCustomScenesFp = csFp;
    const wrap = document.getElementById('customScenesWrap');
    const grid = document.getElementById('customScenesGrid');
    if(cScenes.length > 0){
      wrap.style.display = 'flex';
      grid.innerHTML = cScenes.map(sc=>`
        <div class="scene-item">
          <button class="btn sm ${sc.id===studio.activeSceneId?'on':''}" style="padding-right:26px" onclick="pickScene('${escHtml(sc.id)}')">${escHtml(sc.name)}</button>
          <button class="scene-del" title="删除场景" onclick="cmd('delete_custom_scene',{sceneId:'${escHtml(sc.id)}'})">×</button>
        </div>`).join('');
    } else {
      wrap.style.display = 'none';
      grid.innerHTML = '';
    }
  }

  renderLayerListAndInspector();
  renderStageOverlay();
}

async function poll(){
  try{
    const s = await fetch('/api/state', {cache:'no-store'}).then(r=>r.json());
    lastState = s;
    if(s.width > 0 && s.height > 0){
      streamW = s.width; streamH = s.height;
    }
    if(s.studio && typeof s.studio === 'object'){
      studio = Object.assign({}, studio, s.studio);
      if(dragHoldTarget && Date.now() < dragHoldUntil){
        applyLocalLayerPos(dragHoldTarget.id, dragHoldTarget.kind, dragHoldTarget.x, dragHoldTarget.y);
      }
    }
    studio.mirror = !!s.mirror;
    studio.rotateStep = s.rotateStep || 0;
    studio.bgMode = s.bgMode || 0;
    studio.hairColorId = s.hairColorId ?? studio.hairColorId ?? 0;
    studio.lutPreset = s.lutPreset ?? studio.lutPreset ?? 0;
    studio.effectId = s.effectId || 0;
    studio.isFrozen = !!s.frozen;

    document.getElementById('statTxt').textContent = `${s.width}×${s.height} · ${s.fps}fps · ${(s.kbps/1000).toFixed(1)}Mbps`;
    document.getElementById('gpuTag').textContent = s.gpuRenderer ? (`GPU: ${s.gpuRenderer}` + (s.aiSegAvailable ? ' · AI就绪' : '')) : '';
    const dot = document.getElementById('liveDot');
    dot.className = 'dot' + (!s.streaming ? ' off' : (s.frozen ? ' warn' : ''));

    audioOn = !!s.audio;
    const mb = document.getElementById('micBtn');
    mb.textContent = audioOn ? '麦克风: 开' : '麦克风: 关';
    mb.classList.toggle('on', audioOn);
    document.getElementById('vuFill').style.width = (s.audioLevel||0) + '%';

    const gpuOk = !!s.gpuAvailable;
    const aiOk = !!s.aiSegAvailable;
    const hairOk = !!s.hairSegAvailable;
    document.getElementById('gpuBanner').style.display = gpuOk ? 'none' : 'block';
    document.querySelectorAll('.gpu-ctl').forEach(el=>el.classList.toggle('gpu-lock', !gpuOk));
    document.querySelectorAll('.ai-ctl').forEach(el=>el.classList.toggle('gpu-lock', !aiOk));
    document.querySelectorAll('.hair-ctl').forEach(el=>el.classList.toggle('gpu-lock', !hairOk));

    syncControlsFromState();
  }catch(_e){
    const dot = document.getElementById('liveDot');
    if(dot) dot.className = 'dot off';
  }
}

window.addEventListener('resize', ()=>renderStageOverlay());
initStaticPickers();
syncGuidesBtn();
setInterval(poll, 500);
poll();
startPreview();
</script>
</body>
</html>
)HTML";

/**
 * Pure Full-Bleed Ultra-Low-Latency Clean Feed (/live) for OBS Browser Source!
 * - Zero UI, zero scrollbars, zero borders, auto-reconnect on disconnect/preset change.
 * - On SecureContext (http://127.0.0.1:19000/live via USB hdc fport): uses WebCodecs VideoDecoder
 *   with optimizeForLatency:true -> 0-frame decoder buffer (~35-55ms glass-to-OBS latency!).
 * - On LAN HTTP (http://192.168.x.x:9000/live): auto-falls back to fixed live-edge-pinned MSE fMP4 (~75-110ms).
 */
static const char kWebLiveCleanHtml[] = R"HTML(<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<link rel="icon" type="image/png" href="/logo.png" />
<title>Prism Camera Clean Feed</title>
<style>
html,body{margin:0;padding:0;width:100vw;height:100vh;overflow:hidden;background:#000}
canvas,video{position:fixed;inset:0;width:100vw;height:100vh;object-fit:contain;background:#000;display:none}
</style>
</head>
<body>
<canvas id="cv"></canvas>
<video id="vd" autoplay muted playsinline></video>
<script>
const cv=document.getElementById('cv'), ctx=cv.getContext('2d',{alpha:false,desynchronized:true});
const vd=document.getElementById('vd');
const u32b=v=>new Uint8Array([(v>>>24)&255,(v>>>16)&255,(v>>>8)&255,v&255]);
const hex2=b=>b.toString(16).padStart(2,'0');
function buildAvcC(sps,pps){
  const a=new Uint8Array(11+sps.length+pps.length);
  a[0]=1;a[1]=sps[1];a[2]=sps[2];a[3]=sps[3];a[4]=0xff;a[5]=0xe1;
  a[6]=(sps.length>>8)&255;a[7]=sps.length&255;a.set(sps,8);
  let o=8+sps.length;a[o++]=1;a[o++]=(pps.length>>8)&255;a[o++]=pps.length&255;a.set(pps,o);
  return a;
}
function box(type,...parts){
  let len=8; parts.forEach(p=>len+=p.length);
  const out=new Uint8Array(len); out.set(u32b(len),0);
  for(let i=0;i<4;i++)out[4+i]=type.charCodeAt(i);
  let off=8; parts.forEach(p=>{out.set(p,off);off+=p.length;});
  return out;
}
function buildInit(sps,pps,w,h){
  const avcc=buildAvcC(sps,pps);
  const ftyp=box('ftyp',new Uint8Array([0x69,0x73,0x6f,0x6d,0,0,0,1,0x69,0x73,0x6f,0x6d,0x61,0x76,0x63,0x31]));
  const mvhd=box('mvhd',new Uint8Array([0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x03,0xe8,0,0,0,0,0,1,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x40,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,2]));
  const tkhd=new Uint8Array(84); tkhd[3]=7; tkhd[15]=1; tkhd[41]=1; tkhd[57]=1; tkhd[72]=0x40;
  tkhd[76]=(w>>8)&255; tkhd[77]=w&255; tkhd[80]=(h>>8)&255; tkhd[81]=h&255;
  const mdhd=box('mdhd',new Uint8Array([0,0,0,0,0,0,0,0,0,0,0,0,0,1,0x5f,0x90,0,0,0,0,0x55,0xc4,0,0]));
  const hdlr=box('hdlr',new Uint8Array([0,0,0,0,0,0,0,0,0x76,0x69,0x64,0x65,0,0,0,0,0,0,0,0,0,0,0,0,0x56,0x69,0x64,0x00]));
  const vmhd=box('vmhd',new Uint8Array([0,0,0,1,0,0,0,0,0,0,0,0]));
  const dinf=box('dinf',box('dref',new Uint8Array([0,0,0,0,0,0,0,1]),box('url ',new Uint8Array([0,0,0,1]))));
  const avc1H=new Uint8Array(78); avc1H[7]=1; avc1H[24]=(w>>8)&255; avc1H[25]=w&255; avc1H[26]=(h>>8)&255; avc1H[27]=h&255;
  avc1H[29]=0x48; avc1H[33]=0x48; avc1H[41]=1; avc1H[75]=0x18; avc1H[76]=0xff; avc1H[77]=0xff;
  const stsd=box('stsd',new Uint8Array([0,0,0,0,0,0,0,1]),box('avc1',avc1H,box('avcC',avcc)));
  const e4=new Uint8Array(8);
  const stbl=box('stbl',stsd,box('stts',e4),box('stsc',e4),box('stsz',new Uint8Array(12)),box('stco',e4));
  const trak=box('trak',box('tkhd',tkhd),box('mdia',mdhd,hdlr,box('minf',vmhd,dinf,stbl)));
  const mvex=box('mvex',box('trex',new Uint8Array([0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0])));
  const moov=box('moov',mvhd,trak,mvex);
  const out=new Uint8Array(ftyp.length+moov.length); out.set(ftyp,0); out.set(moov,ftyp.length); return out;
}
function buildFrag(seq,dts,dur,nal,isKey){
  const body=new Uint8Array(4+nal.length); body.set(u32b(nal.length),0); body.set(nal,4);
  const mfhd=box('mfhd',new Uint8Array([0,0,0,0,...u32b(seq)]));
  const tfhd=box('tfhd',new Uint8Array([0,0x02,0,0,...u32b(1)]));
  const tfdt=box('tfdt',new Uint8Array([0,0,0,0,...u32b(dts>>>0)]));
  const trun=new Uint8Array(24); trun[2]=0x07; trun[3]=0x01;
  trun.set(u32b(1),4); trun.set(u32b(dur),12); trun.set(u32b(body.length),16);
  trun.set(u32b(isKey?0x02000000:0x01010000),20);
  const moof=box('moof',mfhd,box('traf',tfhd,tfdt,box('trun',trun)));
  new DataView(moof.buffer).setUint32(moof.length-16, moof.length+8);
  const mdat=box('mdat',body);
  const seg=new Uint8Array(moof.length+mdat.length); seg.set(moof,0); seg.set(mdat,moof.length); return seg;
}
function sameBytes(a,b){
  if(!a||!b||a.length!==b.length)return false;
  for(let i=0;i<a.length;i++) if(a[i]!==b[i]) return false;
  return true;
}

async function runWebCodecs(){
  cv.style.display='block'; vd.style.display='none';
  let dec=null, sps=null, pps=null, configured=false, waitKey=true, ts=0;
  let cfgSps=null, cfgPps=null;
  const openDec=(s,p)=>{
    if(dec){ try{dec.close();}catch(_e){} }
    const codec=`avc1.${hex2(s[1])}${hex2(s[2])}${hex2(s[3])}`;
    dec=new VideoDecoder({
      output(frame){
        if(cv.width!==frame.displayWidth||cv.height!==frame.displayHeight){
          cv.width=frame.displayWidth; cv.height=frame.displayHeight;
        }
        ctx.drawImage(frame,0,0);
        frame.close();
      },
      error(){ configured=false; waitKey=true; }
    });
    dec.configure({codec, description:buildAvcC(s,p), optimizeForLatency:true, hardwareAcceleration:'prefer-hardware'});
    cfgSps=new Uint8Array(s); cfgPps=new Uint8Array(p);
    configured=true; waitKey=true;
  };
  const resp=await fetch('/live.h264',{cache:'no-store'});
  const reader=resp.body.getReader();
  let buf=new Uint8Array(0);
  while(true){
    const {done,value}=await reader.read();
    if(done)break;
    const next=new Uint8Array(buf.length+value.length); next.set(buf,0); next.set(value,buf.length); buf=next;
    const starts=[];
    for(let i=0;i<buf.length-4;i++){
      if(buf[i]===0&&buf[i+1]===0&&(buf[i+2]===1||(buf[i+2]===0&&buf[i+3]===1))){
        starts.push({pos:i,len:buf[i+2]===1?3:4}); i+=2;
      }
    }
    if(starts.length<2)continue;
    for(let k=0;k<starts.length-1;k++){
      const nal=buf.subarray(starts[k].pos+starts[k].len, starts[k+1].pos);
      if(!nal.length)continue;
      const nt=nal[0]&0x1f;
      if(nt===7){ sps=new Uint8Array(nal); }
      else if(nt===8){ pps=new Uint8Array(nal); }
      else if(nt===5||nt===1){
        if(sps&&pps&&(!configured||!sameBytes(sps,cfgSps)||!sameBytes(pps,cfgPps))){
          if(nt===5) openDec(sps,pps);
        }
        if(!configured)continue;
        if(waitKey && nt!==5)continue;
        if(dec.decodeQueueSize>4 && nt!==5){ waitKey=true; continue; }
        waitKey=false;
        const avccSample=new Uint8Array(4+nal.length);
        avccSample.set(u32b(nal.length),0); avccSample.set(nal,4);
        dec.decode(new EncodedVideoChunk({type:nt===5?'key':'delta', timestamp:ts, data:avccSample}));
        ts+=33333;
      }
    }
    buf=buf.slice(starts[starts.length-1].pos);
  }
  if(dec){ try{dec.close();}catch(_e){} }
}

async function runMse(){
  vd.style.display='block'; cv.style.display='none';
  let w=1080, h=1920;
  try{
    const st=await fetch('/api/state',{cache:'no-store'}).then(r=>r.json());
    if(st.width>0&&st.height>0){ w=st.width; h=st.height; }
  }catch(_e){}
  const ms=new MediaSource();
  const url=URL.createObjectURL(ms);
  vd.src=url;
  await new Promise(r=>ms.addEventListener('sourceopen',r,{once:true}));
  let sb=null, q=[], initSent=false, sps=null, pps=null, cfgSps=null, cfgPps=null, seq=1, dts=0;
  function pump(){
    if(!sb||sb.updating||!q.length)return;
    try{
      if(vd.buffered.length>0){
        const start=vd.buffered.start(0), end=vd.buffered.end(vd.buffered.length-1);
        if(end - start > 12){ sb.remove(start, end - 3); return; }
      }
      sb.appendBuffer(q.shift());
      if(vd.buffered.length>0){
        const end=vd.buffered.end(vd.buffered.length-1);
        if(end - vd.currentTime > 0.08) vd.currentTime = Math.max(0, end - 0.015);
      }
      if(vd.paused) vd.play().catch(()=>{});
    }catch(_e){}
  }
  try{
    const resp=await fetch('/live.h264',{cache:'no-store'});
    const reader=resp.body.getReader();
    let buf=new Uint8Array(0);
    while(true){
      const {done,value}=await reader.read();
      if(done)break;
      const next=new Uint8Array(buf.length+value.length); next.set(buf,0); next.set(value,buf.length); buf=next;
      const starts=[];
      for(let i=0;i<buf.length-4;i++){
        if(buf[i]===0&&buf[i+1]===0&&(buf[i+2]===1||(buf[i+2]===0&&buf[i+3]===1))){
          starts.push({pos:i,len:buf[i+2]===1?3:4}); i+=2;
        }
      }
      if(starts.length<2)continue;
      for(let k=0;k<starts.length-1;k++){
        const nal=buf.subarray(starts[k].pos+starts[k].len, starts[k+1].pos);
        if(!nal.length)continue;
        const nt=nal[0]&0x1f;
        if(nt===7){ sps=new Uint8Array(nal); }
        else if(nt===8){ pps=new Uint8Array(nal); }
        else if(nt===5||nt===1){
          if(initSent&&sps&&pps&&nt===5&&(!sameBytes(sps,cfgSps)||!sameBytes(pps,cfgPps))){
            throw new Error('SPS_CHANGED');
          }
          if(!initSent&&sps&&pps&&nt===5){
            const mime=`video/mp4; codecs="avc1.${hex2(sps[1])}${hex2(sps[2])}${hex2(sps[3])}"`;
            sb=ms.addSourceBuffer(mime); sb.mode='segments'; sb.addEventListener('updateend',pump);
            cfgSps=new Uint8Array(sps); cfgPps=new Uint8Array(pps);
            q.push(buildInit(sps,pps,w,h)); initSent=true;
          }
          if(initSent){
            if(q.length>4 && nt===5) q.length=0;
            if(q.length<6){ q.push(buildFrag(seq++,dts,3000,nal,nt===5)); dts+=3000; pump(); }
          }
        }
      }
      buf=buf.slice(starts[starts.length-1].pos);
    }
  } finally {
    URL.revokeObjectURL(url);
  }
}

(async function loop(){
  while(true){
    try{
      if(typeof VideoDecoder==='function') await runWebCodecs();
      else await runMse();
    }catch(_e){}
    await new Promise(r=>setTimeout(r,350));
  }
})();
</script>
</body>
</html>
)HTML";

} // namespace prismcam

#endif // PRISM_CAM_WEB_STUDIO_HTML_H
