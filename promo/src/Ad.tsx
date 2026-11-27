import React from 'react';
import {AbsoluteFill, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {loadFont} from '@remotion/google-fonts/Inter';
import {
  ACCENT, BAR, BASE, CAPTIONS, DH, DRAGS, DW, WINDOWS, KEYS, Kind, Rect, Span,
  cellAt, clamp, cursorAt, easeOut, edge, gridInfo, keyAmt, tileRect, winState, GRID_CHANGES,
} from './script';

const {fontFamily} = loadFont('normal', {weights: ['500', '700', '800', '900'], subsets: ['latin']});
const MONO = "'DejaVu Sans Mono', Menlo, Consolas, monospace";

/* ---------- window contents ---------- */
const Bar: React.FC<{w: number; pct: number[]; color: string; gap?: number}> = ({pct, color, gap = 7}) => (
  <div style={{display: 'flex', flexDirection: 'column', gap}}>
    {pct.map((p, i) => (
      <div key={i} style={{height: 7, width: `${p}%`, borderRadius: 4, background: color, opacity: 0.85}} />
    ))}
  </div>
);

const Content: React.FC<{kind: Kind}> = ({kind}) => {
  switch (kind) {
    case 'chat':
      return (
        <div style={{height: '100%', background: '#161a2e', padding: 10, display: 'flex', flexDirection: 'column', gap: 8, boxSizing: 'border-box'}}>
          {[['l', 70], ['r', 55], ['l', 85], ['r', 40], ['l', 60], ['r', 75], ['l', 45]].map(([s, w], i) => (
            <div key={i} style={{alignSelf: s === 'l' ? 'flex-start' : 'flex-end', width: `${w}%`, height: 22, borderRadius: 11, background: s === 'l' ? '#2b3158' : '#7c5cff'}} />
          ))}
          <div style={{marginTop: 'auto', height: 26, borderRadius: 13, background: '#232948'}} />
        </div>
      );
    case 'notes':
      return (
        <div style={{height: '100%', background: '#fff3c4', padding: 14, boxSizing: 'border-box'}}>
          <Bar w={0} pct={[70, 90, 80, 55, 85, 40, 75]} color="#c9a227" gap={12} />
        </div>
      );
    case 'editor':
      return (
        <div style={{height: '100%', background: '#0f1424', display: 'flex', boxSizing: 'border-box'}}>
          <div style={{width: 34, background: '#0b0f1c', padding: '12px 0', display: 'flex', flexDirection: 'column', gap: 11, alignItems: 'center'}}>
            {Array.from({length: 14}).map((_, i) => (<div key={i} style={{width: 12, height: 5, borderRadius: 3, background: '#34406a'}} />))}
          </div>
          <div style={{flex: 1, padding: 12, display: 'flex', flexDirection: 'column', gap: 11, overflow: 'hidden'}}>
            {[[0, 30, '#c678dd'], [1, 55, '#61afef'], [1, 40, '#98c379'], [2, 65, '#e5c07b'], [2, 35, '#61afef'], [1, 25, '#c678dd'], [0, 15, '#98c379'], [0, 45, '#e06c75'], [1, 70, '#61afef'], [2, 50, '#e5c07b'], [2, 30, '#98c379'], [1, 60, '#c678dd'], [0, 20, '#61afef'], [0, 38, '#e5c07b']].map(([ind, w, c], i) => (
              <div key={i} style={{marginLeft: (ind as number) * 22, width: `${w}%`, height: 7, borderRadius: 4, background: c as string, opacity: 0.9, flexShrink: 0}} />
            ))}
          </div>
        </div>
      );
    case 'terminal':
      return (
        <div style={{height: '100%', background: '#0a0c12', padding: 12, boxSizing: 'border-box', fontFamily: MONO, fontSize: 14, color: '#7ee787', lineHeight: 1.5, overflow: 'hidden', whiteSpace: 'nowrap'}}>
          <div>$ git status</div>
          <div style={{color: '#8b93a7'}}>On branch main</div>
          <div>$ npm run build</div>
          <div style={{color: '#8b93a7'}}>built in 1.2s</div>
          <div>$ ls ~/projects</div>
          <div style={{color: '#79c0ff'}}>api  web  docs  tools</div>
          <div>$ <span style={{background: '#7ee787', color: '#7ee787'}}>_</span></div>
        </div>
      );
    case 'photos':
      return (
        <div style={{height: '100%', position: 'relative', background: 'linear-gradient(180deg,#ff9a56 0%,#ff5e8a 45%,#3b2a7a 100%)', overflow: 'hidden'}}>
          <div style={{position: 'absolute', left: '62%', top: '16%', width: '22%', aspectRatio: '1', borderRadius: '50%', background: '#fff1b8'}} />
          <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, height: '50%', background: '#2a1f5e', clipPath: 'polygon(0 100%,0 55%,22% 20%,40% 60%,62% 10%,84% 55%,100% 30%,100% 100%)'}} />
          <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, height: '28%', background: '#150f38', clipPath: 'polygon(0 100%,0 60%,30% 25%,55% 70%,80% 30%,100% 65%,100% 100%)'}} />
        </div>
      );
    case 'browser':
      return (
        <div style={{height: '100%', background: '#f3f5fb', boxSizing: 'border-box', padding: 10, display: 'flex', flexDirection: 'column', gap: 10}}>
          <div style={{height: 22, borderRadius: 11, background: '#dde2f0'}} />
          <div style={{flex: 1, display: 'grid', gridTemplateColumns: '1fr 1fr', gridAutoRows: '1fr', gap: 10, minHeight: 0}}>
            {['#ffd6d6', '#d6e4ff', '#d9f5e1', '#ffe9c7'].map((c, i) => (<div key={i} style={{background: c, borderRadius: 8}} />))}
          </div>
        </div>
      );
  }
};

const Win: React.FC<{kind: Kind; frame: number; index: number}> = ({kind, frame, index}) => {
  const {fps} = useVideoConfig();
  const w = WINDOWS.find((x) => x.id === kind)!;
  const st = winState(kind, frame);
  const pop = spring({frame: frame - (4 + index * 6), fps, config: {damping: 14}});
  const r = st.rect;
  const lift = st.dragging ? 1 : 0;
  return (
    <div style={{
      position: 'absolute', left: r.x, top: r.y, width: r.w, height: r.h, zIndex: Math.round(st.touch + 2000),
      opacity: clamp(pop * 1.4, 0, 1), transform: `scale(${(0.85 + 0.15 * pop) * (1 + 0.015 * lift)})`,
      borderRadius: 10, overflow: 'hidden', background: '#111',
      boxShadow: `0 ${6 + 14 * lift}px ${20 + 26 * lift}px rgba(0,0,0,${0.45 + 0.1 * lift}), 0 0 0 1px rgba(255,255,255,0.12), 0 0 ${34 * st.glow}px ${ACCENT}`,
      outline: st.glow > 0 ? `3px solid rgba(31,182,255,${st.glow})` : 'none',
    }}>
      <div style={{height: 28, background: '#1d2238', display: 'flex', alignItems: 'center', padding: '0 10px', gap: 6, position: 'relative'}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((c) => (<div key={c} style={{width: 10, height: 10, borderRadius: 5, background: c}} />))}
        <div style={{position: 'absolute', left: 0, right: 0, textAlign: 'center', color: '#cfd6ee', fontSize: 13, fontWeight: 700, letterSpacing: 0.3}}>{w.title}</div>
        <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, height: 2, background: w.color, opacity: 0.9}} />
      </div>
      <div style={{height: r.h - 28}}><Content kind={kind} /></div>
    </div>
  );
};

/* ---------- grid overlay ---------- */
const GridOverlay: React.FC<{frame: number}> = ({frame}) => {
  const d = DRAGS.find((x) => frame >= x.down && frame <= Math.min(x.alt[1], x.up) + 10 && x.alt[0] <= x.up && frame >= x.alt[0]);
  if (!d) return null;
  const end = Math.min(d.alt[1], d.up);
  const alpha = clamp((frame - d.alt[0]) / 8, 0, 1) * (1 - clamp((frame - end) / 8, 0, 1));
  if (alpha <= 0) return null;
  const gi = gridInfo(frame);
  const W = DW, H = DH - BAR;
  const fc = Math.min(frame, d.up);
  const cur = cursorAt(fc);
  const g = {cols: gi.cols, rows: gi.rows};
  const cell = cellAt(cur.x, cur.y, g);
  let sp: Span = {c0: cell.c, c1: cell.c, r0: cell.r, r1: cell.r};
  if (d.shift && fc >= d.shift[0]) {
    const a = cur0(d.shift[0]);
    const ac = cellAt(a.x, a.y, gridInfo(d.shift[0]));
    sp = {c0: Math.min(ac.c, cell.c), c1: Math.max(ac.c, cell.c), r0: Math.min(ac.r, cell.r), r1: Math.max(ac.r, cell.r)};
  }
  const cx = (i: number) => edge(i, gi.cols, gi.pc, gi.t) * W;
  const ry = (i: number) => edge(i, gi.rows, gi.pr, gi.t) * H;
  const nC = Math.max(gi.cols, gi.pc), nR = Math.max(gi.rows, gi.pr);
  const lineOp = (i: number, n: number, pn: number) => (i > n ? 1 - gi.t : i > pn ? gi.t : 1);
  const hl = {x: cx(sp.c0), y: ry(sp.r0), w: cx(sp.c1 + 1) - cx(sp.c0), h: ry(sp.r1 + 1) - ry(sp.r0)};
  const spanning = sp.c1 > sp.c0 || sp.r1 > sp.r0;
  return (
    <div style={{position: 'absolute', left: 0, top: BAR, width: W, height: H, opacity: alpha, zIndex: 5000, background: 'rgba(31,182,255,0.07)'}}>
      {Array.from({length: nC + 1}).map((_, i) => (
        <div key={'c' + i} style={{position: 'absolute', left: cx(i) - 1, top: 0, width: 2, height: H, background: ACCENT, opacity: 0.55 * lineOp(i, gi.cols, gi.pc)}} />
      ))}
      {Array.from({length: nR + 1}).map((_, i) => (
        <div key={'r' + i} style={{position: 'absolute', top: ry(i) - 1, left: 0, height: 2, width: W, background: ACCENT, opacity: 0.55 * lineOp(i, gi.rows, gi.pr)}} />
      ))}
      <div style={{
        position: 'absolute', left: hl.x + 3, top: hl.y + 3, width: hl.w - 6, height: hl.h - 6, borderRadius: 10,
        background: `rgba(31,182,255,${spanning ? 0.38 : 0.34})`, border: `3px solid ${ACCENT}`,
        boxShadow: `0 0 34px ${ACCENT}, inset 0 0 30px rgba(31,182,255,0.35)`,
      }} />
    </div>
  );
};
const cur0 = (f: number) => cursorAt(f);

/* ---------- cursor ---------- */
const Cursor: React.FC<{frame: number}> = ({frame}) => {
  const c = cursorAt(frame);
  const op = clamp((frame - 190) / 10, 0, 1) * (1 - clamp((frame - 1148) / 14, 0, 1));
  const down = KEYS.mouse.some(([s, e]) => frame >= s && frame < e);
  const ripples: number[] = [];
  DRAGS.forEach((d) => { ripples.push(d.down, d.up); });
  return (
    <>
      {ripples.map((s, i) => {
        const t = (frame - s) / 16;
        if (t < 0 || t > 1) return null;
        const p = cursorAt(s);
        return <div key={i} style={{position: 'absolute', zIndex: 9000, left: p.x - 24, top: p.y - 24, width: 48, height: 48, borderRadius: 24, border: `3px solid ${ACCENT}`, opacity: (1 - t) * 0.9 * op, transform: `scale(${0.3 + easeOut(t) * 1.1})`}} />;
      })}
      <svg width={40} height={44} viewBox="0 0 24 28" style={{position: 'absolute', zIndex: 9001, left: c.x - 2, top: c.y - 2, opacity: op, transform: `scale(${down ? 0.88 : 1})`, transformOrigin: '2px 2px', filter: 'drop-shadow(0 4px 6px rgba(0,0,0,0.6))'}}>
        <path d="M2 2 L2 22 L7.5 17 L11.2 26 L15 24.4 L11.3 15.8 L19 15.8 Z" fill="#fff" stroke="#0a0c14" strokeWidth={1.6} strokeLinejoin="round" />
      </svg>
    </>
  );
};

/* ---------- desktop ---------- */
const Desktop: React.FC<{frame: number}> = ({frame}) => {
  const gi = gridInfo(frame);
  const status = `${gi.rows}:${gi.cols}`;
  const banner = [...GRID_CHANGES].reverse().find((g) => g.f > 0 && frame >= g.f && frame < g.f + 48);
  const bt = banner ? frame - banner.f : 0;
  const order = WINDOWS.map((w, i) => ({w, i}));
  return (
    <div style={{position: 'absolute', left: 0, top: 0, width: DW, height: DH, overflow: 'hidden', borderRadius: 14, background: 'linear-gradient(120deg,#1a1d4d 0%,#3b1f6e 45%,#0f3f66 100%)'}}>
      <div style={{position: 'absolute', left: 0, top: 0, width: DW, height: BAR, background: 'rgba(8,11,26,0.92)', zIndex: 6000, display: 'flex', alignItems: 'center', padding: '0 18px', boxSizing: 'border-box', color: '#c9d1ec', fontSize: 16, fontWeight: 700, borderBottom: '1px solid rgba(255,255,255,0.08)'}}>
        <span style={{opacity: 0.9}}>Activities</span>
        <span style={{marginLeft: 26, opacity: 0.55}}>DP-1</span>
        <span style={{position: 'absolute', left: '50%', transform: 'translateX(-50%)', opacity: 0.8}}>Thu 10:42</span>
        <div style={{marginLeft: 'auto', display: 'flex', flexDirection: 'column', alignItems: 'center', lineHeight: 1, fontSize: 13, fontWeight: 900, color: ACCENT, fontFamily: MONO, padding: '3px 9px', border: `1px solid ${ACCENT}`, borderRadius: 6, background: 'rgba(31,182,255,0.12)'}}>
          <span>UW</span><span style={{marginTop: 2}}>{status}</span>
        </div>
      </div>
      {order.map(({w, i}) => (<Win key={w.id} kind={w.id} frame={frame} index={i} />))}
      <GridOverlay frame={frame} />
      {banner && (
        <div style={{position: 'absolute', left: '50%', top: BAR + 26, zIndex: 7000, transform: `translateX(-50%) translateY(${(1 - easeOut(bt / 8)) * -16}px)`, opacity: easeOut(bt / 6) * (1 - clamp((bt - 38) / 10, 0, 1)),
          padding: '14px 30px', borderRadius: 16, background: 'rgba(8,11,26,0.92)', border: `2px solid ${ACCENT}`, boxShadow: `0 0 30px rgba(31,182,255,0.5)`, color: '#fff', fontSize: 30, fontWeight: 800, whiteSpace: 'nowrap'}}>
          DP-1: <span style={{color: ACCENT}}>{banner.cols} columns × {banner.rows} rows</span>
        </div>
      )}
      <Cursor frame={frame} />
    </div>
  );
};

/* ---------- keyboard ---------- */
const Key: React.FC<{label: string; sub: string; w: number; p: number; size?: number}> = ({label, sub, w, p, size = 44}) => (
  <div style={{width: w, textAlign: 'center'}}>
    <div style={{position: 'relative', height: 118, borderRadius: 20, background: '#252b48', border: '2px solid #3a4270', boxShadow: p > 0.05 ? `0 0 ${46 * p}px ${ACCENT}` : '0 8px 0 #0b0e1d', transform: `translateY(${p * 8}px)`, overflow: 'hidden', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: size, fontWeight: 900, color: p > 0.5 ? '#04121c' : '#e6ebff'}}>
      <div style={{position: 'absolute', inset: 0, background: ACCENT, opacity: p}} />
      <span style={{position: 'relative'}}>{label}</span>
    </div>
    <div style={{marginTop: 16, fontSize: 21, fontWeight: 700, color: p > 0.5 ? ACCENT : '#8e98c4'}}>{sub}</div>
  </div>
);

const Keyboard: React.FC<{frame: number}> = ({frame}) => {
  const gi = gridInfo(frame);
  const mouse = keyAmt('mouse', frame);
  const bump = gi.changed && gi.since < 14 ? 1 + 0.1 * (1 - gi.since / 14) : 1;
  return (
    <>
      <div style={{position: 'absolute', left: 100, top: 0, width: 1190, height: 250, borderRadius: 30, background: 'rgba(14,18,40,0.8)', border: '1px solid rgba(255,255,255,0.1)', display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 18, paddingBottom: 6, boxSizing: 'border-box'}}>
        <Key label="Shift" sub="span" w={230} p={keyAmt('shift', frame)} />
        <Key label="Alt" sub="grid" w={170} p={keyAmt('alt', frame)} />
        <div style={{width: 40}} />
        <Key label="A" sub="+ row" w={120} p={keyAmt('a', frame)} />
        <Key label="Z" sub="− row" w={120} p={keyAmt('z', frame)} />
        <Key label="C" sub="+ col" w={120} p={keyAmt('c', frame)} />
        <Key label="X" sub="− col" w={120} p={keyAmt('x', frame)} />
      </div>
      <div style={{position: 'absolute', left: 1340, top: 20, width: 100, textAlign: 'center'}}>
        <div style={{position: 'relative', width: 100, height: 156, borderRadius: 50, background: '#252b48', border: '2px solid #3a4270', overflow: 'hidden'}}>
          <div style={{position: 'absolute', left: 0, top: 0, width: 49, height: 70, background: ACCENT, opacity: mouse, boxShadow: `0 0 30px ${ACCENT}`}} />
          <div style={{position: 'absolute', left: 49, top: 0, width: 2, height: 70, background: '#3a4270'}} />
          <div style={{position: 'absolute', left: 0, top: 68, width: 100, height: 2, background: '#3a4270'}} />
        </div>
        <div style={{marginTop: 14, fontSize: 21, fontWeight: 700, color: mouse > 0.5 ? ACCENT : '#8e98c4'}}>drag</div>
      </div>
      <div style={{position: 'absolute', left: 1500, top: 0, width: 320, height: 250, borderRadius: 30, background: 'rgba(14,18,40,0.8)', border: '1px solid rgba(255,255,255,0.1)', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center'}}>
        <div style={{transform: `scale(${bump})`, display: 'flex', flexDirection: 'column', alignItems: 'center', fontFamily: MONO, fontWeight: 900, color: ACCENT, lineHeight: 1, padding: '14px 34px', border: `3px solid ${ACCENT}`, borderRadius: 18, background: 'rgba(31,182,255,0.12)', boxShadow: `0 0 ${20 + 30 * (bump - 1) * 10}px rgba(31,182,255,0.45)`}}>
          <span style={{fontSize: 64}}>UW</span>
          <span style={{fontSize: 64, marginTop: 6}}>{gi.rows}:{gi.cols}</span>
        </div>
        <div style={{marginTop: 18, fontSize: 21, fontWeight: 700, color: '#8e98c4'}}>status · rows:cols</div>
      </div>
    </>
  );
};

/* ---------- caption ---------- */
const Caption: React.FC<{frame: number}> = ({frame}) => {
  const {fps} = useVideoConfig();
  return (
    <>
      {CAPTIONS.map((c, i) => {
        if (frame < c.s || frame > c.e + 2) return null;
        const t = spring({frame: frame - c.s, fps, config: {damping: 16, stiffness: 160}});
        const out = 1 - clamp((frame - (c.e - 6)) / 6, 0, 1);
        const parts = c.t.split(/(\[[^\]]+\])/g).filter(Boolean);
        return (
          <div key={i} style={{position: 'absolute', left: 0, right: 0, top: 38, height: 100, display: 'flex', justifyContent: 'center', alignItems: 'center', opacity: clamp(t, 0, 1) * out, transform: `translateY(${(1 - t) * 24}px)`, fontSize: 56, fontWeight: 900, color: '#fff', letterSpacing: -1, whiteSpace: 'pre', textShadow: '0 4px 24px rgba(0,0,0,0.5)'}}>
            {parts.map((p, j) => p.startsWith('[') ? <span key={j} style={{color: ACCENT}}>{p.slice(1, -1)}</span> : <span key={j}>{p}</span>)}
          </div>
        );
      })}
    </>
  );
};

/* ---------- displays scene ---------- */
const Monitor: React.FC<{w: number; h: number; cols: number; rows: number; tiles: (Span & {color: string})[]; f: number; delay: number; label: string; sub: string}> = ({w, h, cols, rows, tiles, f, delay, label, sub}) => {
  const {fps} = useVideoConfig();
  const pop = spring({frame: f - delay, fps, config: {damping: 15}});
  const inner = {w: w - 24, h: h - 24};
  return (
    <div style={{width: w, textAlign: 'center', opacity: clamp(pop, 0, 1), transform: `translateY(${(1 - pop) * 40}px)`}}>
      <div style={{width: w, height: h, borderRadius: 16, background: '#05070f', border: '2px solid #3a4270', padding: 12, boxSizing: 'border-box', boxShadow: '0 20px 50px rgba(0,0,0,0.5)'}}>
        <div style={{position: 'relative', width: inner.w, height: inner.h, borderRadius: 6, overflow: 'hidden', background: 'linear-gradient(120deg,#1a1d4d,#3b1f6e 50%,#0f3f66)'}}>
          {Array.from({length: cols + 1}).map((_, i) => (<div key={'c' + i} style={{position: 'absolute', left: (i * inner.w) / cols - 1, top: 0, width: 2, height: inner.h, background: ACCENT, opacity: 0.45}} />))}
          {Array.from({length: rows + 1}).map((_, i) => (<div key={'r' + i} style={{position: 'absolute', top: (i * inner.h) / rows - 1, left: 0, height: 2, width: inner.w, background: ACCENT, opacity: 0.45}} />))}
          {tiles.map((t, i) => {
            const s = spring({frame: f - delay - 14 - i * 5, fps, config: {damping: 14}});
            const cw = inner.w / cols, rh = inner.h / rows;
            return <div key={i} style={{position: 'absolute', left: t.c0 * cw + 4, top: t.r0 * rh + 4, width: (t.c1 - t.c0 + 1) * cw - 8, height: (t.r1 - t.r0 + 1) * rh - 8, borderRadius: 8, background: t.color, opacity: clamp(s, 0, 1) * 0.92, transform: `scale(${0.8 + 0.2 * s})`}} />;
          })}
        </div>
      </div>
      <div style={{marginTop: 22, fontSize: 34, fontWeight: 900, color: '#fff'}}>{label}</div>
      <div style={{marginTop: 4, fontSize: 26, fontWeight: 700, color: ACCENT}}>{sub}</div>
    </div>
  );
};

const PLATFORMS = [
  {name: 'Linux', sub: 'KDE Plasma · KWin', keys: 'Meta+Alt+1–8', ind: 'Panel widget'},
  {name: 'macOS', sub: 'Menu bar app', keys: 'Cmd+Option+1–8', ind: 'Menu bar'},
  {name: 'Windows', sub: 'Tray app', keys: 'Ctrl+Alt+1–8', ind: 'Tray icon'},
];

const Displays: React.FC<{frame: number}> = ({frame}) => {
  const {fps} = useVideoConfig();
  const f = frame - 1162;
  const op = clamp(f / 12, 0, 1) * (1 - clamp((frame - 1318) / 14, 0, 1));
  if (op <= 0) return null;
  const c = ['#7c5cff', '#2f81f7', '#22c55e', '#ff6b6b', '#e6b422'];
  return (
    <div style={{position: 'absolute', inset: 0, opacity: op}}>
      <div style={{position: 'absolute', left: 0, right: 0, top: 170, display: 'flex', justifyContent: 'center', alignItems: 'flex-start', gap: 70}}>
        <Monitor w={1000} h={281} cols={8} rows={2} f={f} delay={4} label="DP-1 · 32:9" sub="8 columns × 2 rows   UW 2:8"
          tiles={[{c0: 0, c1: 1, r0: 0, r1: 1, color: c[0]}, {c0: 2, c1: 4, r0: 0, r1: 1, color: c[1]}, {c0: 5, c1: 5, r0: 0, r1: 0, color: c[2]}, {c0: 5, c1: 5, r0: 1, r1: 1, color: c[4]}, {c0: 6, c1: 7, r0: 0, r1: 1, color: c[3]}]} />
        <Monitor w={560} h={315} cols={4} rows={3} f={f} delay={14} label="HDMI-1 · 16:9" sub="4 columns × 3 rows   UW 3:4"
          tiles={[{c0: 0, c1: 1, r0: 0, r1: 0, color: c[1]}, {c0: 2, c1: 3, r0: 0, r1: 1, color: c[3]}, {c0: 0, c1: 0, r0: 1, r1: 2, color: c[0]}, {c0: 1, c1: 1, r0: 1, r1: 2, color: c[2]}, {c0: 2, c1: 3, r0: 2, r1: 2, color: c[4]}]} />
      </div>
      <div style={{position: 'absolute', left: 0, right: 0, top: 745, display: 'flex', justifyContent: 'center', gap: 36}}>
        {PLATFORMS.map((p, i) => {
          const s = spring({frame: f - 50 - i * 10, fps, config: {damping: 15}});
          return (
            <div key={p.name} style={{width: 500, padding: '24px 30px', boxSizing: 'border-box', borderRadius: 26, background: 'rgba(14,18,40,0.85)', border: '1px solid rgba(255,255,255,0.14)', opacity: clamp(s, 0, 1), transform: `translateY(${(1 - s) * 40}px)`}}>
              <div style={{display: 'flex', alignItems: 'baseline', justifyContent: 'space-between'}}>
                <span style={{fontSize: 50, fontWeight: 900, color: '#fff'}}>{p.name}</span>
                <span style={{fontSize: 22, fontWeight: 700, color: '#8e98c4'}}>{p.sub}</span>
              </div>
              <div style={{marginTop: 14, fontFamily: MONO, fontSize: 28, fontWeight: 700, color: ACCENT}}>{p.keys}</div>
              <div style={{marginTop: 6, fontSize: 22, fontWeight: 700, color: '#b8c0e6'}}>Status: {p.ind} · UW 3:8</div>
            </div>
          );
        })}
      </div>
    </div>
  );
};

/* ---------- title / end card ---------- */
const TitleText: React.FC<{size: number; t: number}> = ({size, t}) => (
  <div style={{fontSize: size, fontWeight: 900, letterSpacing: -size * 0.03, lineHeight: 1, textAlign: 'center', transform: `scale(${0.9 + 0.1 * t})`, opacity: clamp(t * 1.5, 0, 1), background: `linear-gradient(90deg,#fff 0%,${ACCENT} 100%)`, WebkitBackgroundClip: 'text', color: 'transparent', paddingBottom: 12}}>
    Ultra-W Tiling
  </div>
);

const Hook: React.FC<{frame: number}> = ({frame}) => {
  const {fps} = useVideoConfig();
  const sc = interp(frame, [48, 70, 158, 178], [0, 1, 1, 0]);
  if (sc <= 0) return null;
  const t = spring({frame: frame - 62, fps, config: {damping: 13}});
  const t2 = spring({frame: frame - 92, fps, config: {damping: 15}});
  const out = interp(frame, [160, 178], [1, 0]);
  return (
    <AbsoluteFill style={{background: `rgba(5,8,22,${0.78 * sc})`, justifyContent: 'center', alignItems: 'center', zIndex: 20000}}>
      <div style={{opacity: out, transform: `translateY(${(1 - out) * -30}px)`}}>
        <TitleText size={190} t={t} />
        <div style={{marginTop: 18, textAlign: 'center', fontSize: 62, fontWeight: 800, color: '#dfe6ff', opacity: clamp(t2, 0, 1), transform: `translateY(${(1 - t2) * 30}px)`}}>Tame your ultrawide.</div>
      </div>
    </AbsoluteFill>
  );
};
const interp = (f: number, i: number[], o: number[]) => {
  if (f <= i[0]) return o[0];
  for (let k = 0; k < i.length - 1; k++) if (f <= i[k + 1]) return o[k] + (o[k + 1] - o[k]) * ((f - i[k]) / (i[k + 1] - i[k]));
  return o[o.length - 1];
};

const EndCard: React.FC<{frame: number}> = ({frame}) => {
  const {fps} = useVideoConfig();
  const f = frame - 1330;
  if (f < 0) return null;
  const bg = clamp(f / 14, 0, 1);
  const t = spring({frame: f - 6, fps, config: {damping: 13}});
  const t2 = spring({frame: f - 22, fps, config: {damping: 15}});
  return (
    <AbsoluteFill style={{background: `rgba(5,8,22,${0.94 * bg})`, justifyContent: 'center', alignItems: 'center', zIndex: 21000}}>
      <div style={{position: 'relative'}}>
        <TitleText size={210} t={t} />
        <div style={{marginTop: 20, textAlign: 'center', fontSize: 64, fontWeight: 800, color: '#dfe6ff', opacity: clamp(t2, 0, 1), transform: `translateY(${(1 - t2) * 30}px)`}}>Tame your ultrawide.</div>
        <div style={{marginTop: 54, display: 'flex', justifyContent: 'center', gap: 28}}>
          {['Linux · KDE Plasma', 'macOS', 'Windows'].map((n, i) => {
            const s = spring({frame: f - 34 - i * 8, fps, config: {damping: 15}});
            return <div key={n} style={{padding: '16px 38px', borderRadius: 50, border: `2px solid ${ACCENT}`, background: 'rgba(31,182,255,0.12)', color: '#fff', fontSize: 38, fontWeight: 800, opacity: clamp(s, 0, 1), transform: `translateY(${(1 - s) * 30}px)`}}>{n}</div>;
          })}
        </div>
      </div>
    </AbsoluteFill>
  );
};

/* ---------- root ---------- */
export const Ad: React.FC = () => {
  const frame = useCurrentFrame();
  const deskOut = 1 - clamp((frame - 1148) / 18, 0, 1);
  const kbIn = easeOut((frame - 172) / 26) * deskOut;
  return (
    <AbsoluteFill style={{fontFamily, background: '#070a18', overflow: 'hidden'}}>
      <div style={{position: 'absolute', inset: 0, background: 'radial-gradient(ellipse at 20% 10%, #1b2457 0%, #0b1030 45%, #060818 100%)'}} />
      <div style={{position: 'absolute', width: 900, height: 900, left: 1000 + Math.sin(frame / 120) * 120, top: 300 + Math.cos(frame / 150) * 80, borderRadius: '50%', background: 'radial-gradient(circle, rgba(31,182,255,0.16), transparent 65%)'}} />
      <div style={{position: 'absolute', width: 800, height: 800, left: -200 + Math.cos(frame / 140) * 100, top: 500, borderRadius: '50%', background: 'radial-gradient(circle, rgba(124,92,255,0.18), transparent 65%)'}} />
      <div style={{position: 'absolute', left: 80, top: 165, width: DW, height: DH, opacity: deskOut, transform: `scale(${0.98 + 0.02 * deskOut})`, boxShadow: '0 30px 80px rgba(0,0,0,0.6), 0 0 0 2px #2f3768', borderRadius: 14}}>
        <Desktop frame={frame} />
      </div>
      <div style={{position: 'absolute', left: 80, top: 715, width: DW, height: 250, opacity: kbIn, transform: `translateY(${(1 - kbIn) * 60}px)`}}>
        <Keyboard frame={frame} />
      </div>
      <Caption frame={frame} />
      <Displays frame={frame} />
      <Hook frame={frame} />
      <EndCard frame={frame} />
    </AbsoluteFill>
  );
};
