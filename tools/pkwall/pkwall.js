/* ================= 吃播对战 · 动态墙 (v1.8.7) =================
   改动：按记录条数逐条喂、吃完即停不循环；下落更明显（重力加速+碗弹跳）；
   重新打开可完整重建；系统返回键只关这一层，不退 App。 */
(function () {
  const IMG = window.__PKIMG || {};
  const T = ['#E9A177', '#9CBB92'];
  let S = null, timers = [], live = false, opened = false;

  const fmt = n => (Math.round(n) || 0).toLocaleString('en-US');
  const portionOf = m => m.u ? ((+(m.q || 0) ? Math.round(+m.q * 10) / 10 : '') + m.u) : (Math.round(+m.g || 0) + ' 克');

  function itemsOf(list) {
    return (list || []).map((m, i) => ({
      img: (typeof FOOD_IMG !== 'undefined' && FOOD_IMG[m.n]) || '',
      lbl: portionOf(m),
      k: Math.round(+m.kcal || +m.k || 0),
      t: +m.upd || 0,
      i: i
    })).sort((a, b) => (a.t - b.t) || (a.i - b.i));
  }

  function build() {
    const g = GPT.group;
    const me = g.members.find(x => x.uid === GPT.uid) || { name: '我', kcal: 0, target: 0 };
    const others = g.members.filter(x => x.uid !== GPT.uid);
    const foe = others.slice().sort((a, b) => (+b.kcal || 0) - (+a.kcal || 0))[0] || null;
    const myMeals = (DB.meals || []).filter(x => x.date === todayStr());
    const foeMeals = foe && foe.detail && Array.isArray(foe.detail.meals) ? foe.detail.meals : [];
    const myQ = itemsOf(myMeals), foeQ = itemsOf(foeMeals);
    const sum = a => a.reduce((x, y) => x + y.k, 0);
    /* 从「已经吃掉的部分」开始，桌上这些一条条吃完，正好等于今天真实的摄入 */
    const myReal = +me.kcal || 0, foeReal = foe ? (+foe.kcal || 0) : 0;
    const myBase = Math.max(0, myReal - sum(myQ)), foeBase = Math.max(0, foeReal - sum(foeQ));
    const totalT = g.members.reduce((a, m) => a + (+m.target || 0), 0);
    const used = g.members.reduce((a, m) => a + (+m.kcal || 0), 0);

    S = {
      me: me, foe: foe, others: others, totalT: totalT, poolLeft: totalT - used,
      lanes: [
        { kcal: myBase, real: myReal, target: +me.target || 2000, name: me.name || '我', queue: myQ, kind: 'w', r: 0, done: false },
        {
          kcal: foeBase, real: foeReal, target: foe ? (+foe.target || 2000) : 2000,
          name: foe ? foe.name : '等队友', queue: foeQ, kind: 'o', r: 0, done: false
        }
      ]
    };

    $$('#pkWrap .pkRoom').forEach((el, i) => {
      el.dataset.i = i;
      el.querySelectorAll('.pkNum,.pkCrumb,.pkRing').forEach(n => n.remove());
    });
    $$('#pkWrap .pkAir').forEach(a => a.innerHTML = '');
    $$('#pkWrap .pkDone').forEach(t => { t.classList.remove('on'); t.textContent = ''; });
    mount(0); mount(1);
    S.lanes.forEach((L, i) => { L.r = Math.min(.97, L.kcal / Math.max(L.target, 1)); });
    applyR(0); applyR(1);
    render(0); render(1);

    $('#pkPool').textContent = fmt(S.poolLeft);
    $('#pkPool').classList.toggle('low', S.poolLeft < S.totalT * 0.15);
    $('#pkHint').textContent = others.length ? '按你的记录一条一口 · 吃完就停' : '还没队友，拉一个进来才能对战';

    [0, 1].forEach(i => {
      const L = S.lanes[i], tag = $$('#pkWrap .pkRoom')[i].querySelector('.pkDone');
      if (!L.queue.length) {
        tag.textContent = i === 0 ? '今天还没记录 · 先去记一餐' : (others.length ? '对手今天还没记录' : '等队友加入');
        tag.classList.add('on');
      }
    });
  }

  function mount(i) {
    const L = S.lanes[i];
    const room = $$('#pkWrap .pkRoom')[i];
    const c = room.querySelector('.pkCat'), pose = c.querySelector('.pkPose');
    const k = L.kind === 'w' ? { i: IMG.wi, e: IMG.wb, h: 132, eh: 96 } : { i: IMG.oi, e: IMG.ob, h: 128, eh: 88 };
    pose.innerHTML = '<img class="pkIdle" src="' + k.i + '" style="height:' + k.h + 'px">'
      + '<img class="pkEat" src="' + k.e + '" style="height:' + k.eh + 'px">';
    room.querySelector('.pkHud .nm b').textContent = L.name;
    room.querySelector('.pkHud .nm s').style.background = T[i];
    c.classList.remove('eating', 'hop');
    L.cat = c;
    L.eat = pose.querySelector('.pkEat');
  }

  function applyR(i) {
    const L = S.lanes[i];
    if (!L.cat) return;
    const r = Math.max(0, Math.min(0.98, L.r));
    const k = Math.pow(r, 0.62);            /* 吃到一半就已经明显圆润 */
    const sx = (1 + 0.30 * k).toFixed(3), sy = (1 + 0.045 * k).toFixed(3);
    const base = i === 1 ? 'translateX(-50%) scaleX(-1)' : 'translateX(-50%)';
    L.cat.style.transform = base + ' scale(' + sx + ',' + sy + ')';
  }
  function setR(i, target) {
    const L = S.lanes[i], from = L.r, t0 = performance.now();
    (function step() {
      const k = Math.min(1, (performance.now() - t0) / 1000);
      L.r = from + (target - from) * (1 - Math.pow(1 - k, 2.4));
      applyR(i);
      if (k < 1) requestAnimationFrame(step);
    })();
  }

  function render(i) {
    const L = S.lanes[i], room = $$('#pkWrap .pkRoom')[i];
    room.querySelector('.pkHud .kc b').textContent = fmt(L.kcal);
    room.querySelector('.pkHud .kc i').textContent = 'kcal / ' + fmt(L.target);
    room.querySelector('.pkBar span').style.width = Math.min(100, L.kcal / Math.max(L.target, 1) * 100).toFixed(1) + '%';
    $('#pkSum').textContent = fmt(S.lanes[0].kcal + S.lanes[1].kcal);
  }

  function crumbs(i) {
    const room = $$('#pkWrap .pkRoom')[i];
    for (let k = 0; k < 6; k++) {
      const d = document.createElement('div');
      d.className = 'pkCrumb';
      d.style.left = 'calc(50% + ' + ((i === 1 ? -1 : 1) * (10 + Math.random() * 26)) + 'px)';
      d.style.bottom = (86 + Math.random() * 10) + 'px';
      d.style.setProperty('--dx', ((Math.random() - .5) * 44) + 'px');
      d.style.setProperty('--dy', (-14 - Math.random() * 22) + 'px');
      room.appendChild(d);
      setTimeout(() => d.remove(), 620);
    }
  }

  function bite(i, cb) {
    const L = S.lanes[i], c = L.cat;
    c.classList.add('eating');
    if (L.eat) { L.eat.classList.remove('nib'); void L.eat.offsetWidth; L.eat.classList.add('nib'); }
    crumbs(i);
    setTimeout(() => { c.classList.remove('eating'); setTimeout(cb, 70); }, 720);
  }

  /* 食物从面板顶上掉下来，重力加速，砸进碗里 */
  function drop(i, done) {
    if (!live) return;
    const L = S.lanes[i];
    if (!L.queue.length) { finish(i); return; }
    const f = L.queue.shift();
    const room = $$('#pkWrap .pkRoom')[i], air = room.querySelector('.pkAir');
    const b = document.createElement('div');
    b.className = 'pkBite';
    b.innerHTML = (f.img ? '<img src="' + f.img + '">' : '<i class="pkNoImg">' + (f.lbl || '一份') + '</i>')
      + '<span class="pp">' + (f.lbl || '') + '</span>';
    b.style.left = ((i === 1 ? 40 : 61) + (Math.random() - .5) * 5).toFixed(1) + '%';
    b.style.animationDuration = (1.55 + Math.random() * .3).toFixed(2) + 's';
    b.style.setProperty('--h', Math.max(40, air.clientHeight - 34) + 'px');
    air.appendChild(b);
    b.addEventListener('animationend', function end() {
      b.removeEventListener('animationend', end);
      b.remove();
      if (!live) { done && done(); return; }
      const bowl = room.querySelector('.pkBowl');
      if (bowl) { bowl.classList.remove('hit'); void bowl.offsetWidth; bowl.classList.add('hit'); }
      bite(i, () => {
        if (!live) { done && done(); return; }
        L.kcal += f.k; render(i);
        const n = document.createElement('div');
        n.className = 'pkNum'; n.textContent = '+' + f.k;
        n.style.bottom = '150px'; room.appendChild(n);
        setTimeout(() => n.remove(), 1000);
        setR(i, Math.min(.97, L.kcal / Math.max(L.target, 1)));
        setTimeout(() => { L.cat.classList.add('hop'); setTimeout(() => L.cat.classList.remove('hop'), 540); }, 380);
        done && done();
      });
    });
  }

  function finish(i) {
    const L = S.lanes[i];
    if (L.done) return;
    L.done = true;
    if (L.kcal !== L.real) { L.kcal = L.real; render(i); setR(i, Math.min(.97, L.real / Math.max(L.target, 1))); }
    const tag = $$('#pkWrap .pkRoom')[i].querySelector('.pkDone');
    if (tag) { tag.textContent = '吃完了 · 今天 ' + fmt(L.kcal) + ' 大卡'; tag.classList.add('on'); }
    if (S.lanes[0].done && S.lanes[1].done) $('#pkHint').textContent = '今天的都吃完了 · 明天再来';
  }

  /* 逐条按记录时间顺序喂，吃完即停，不循环 */
  function pump(i) {
    if (!live) return;
    const L = S.lanes[i];
    if (!L.queue.length) { finish(i); return; }
    drop(i, () => {
      if (!live) return;
      if (!L.queue.length) { finish(i); return; }
      timers[i] = setTimeout(() => pump(i), 380 + Math.random() * 260);
    });
  }

  function start() {
    live = true;
    S.lanes.forEach((L, i) => {
      if (!L.queue.length) return;
      timers[i] = setTimeout(() => pump(i), 350 + i * 650);
    });
  }
  function stop() {
    live = false;
    timers.forEach(clearTimeout); timers = [];
    $$('#pkWrap .pkAir').forEach(a => a.innerHTML = '');
  }

  function close(fromPop) {
    const w = $('#pkWrap');
    if (!w || w.hidden) return;
    w.hidden = true;
    document.body.classList.remove('pkLock');
    stop();
    opened = false;
    if (!fromPop && history.state && history.state.pk) { try { history.back(); } catch (e) { } }
  }

  window.pkOpen = function () {
    if (!GPT || !GPT.group) { if (typeof toast === 'function') toast('先加入一个小组'); return false; }
    const w = $('#pkWrap');
    if (!w) return false;
    stop();
    build();
    w.hidden = false;
    document.body.classList.add('pkLock');
    opened = true;
    if (!(history.state && history.state.pk)) { try { history.pushState({ pk: 1 }, ''); } catch (e) { } }
    start();
    return true;
  };
  window.pkClose = function () { close(false); };
  window.addEventListener('popstate', () => { if (opened) close(true); });

  /* 用事件委托，组队页重渲染多少次入口都还能点 */
  document.addEventListener('click', function (e) {
    if (e.target.closest('#pkEntry')) { window.pkOpen(); return; }
    if (e.target.closest('#pkClose')) { close(false); }
  }, false);
})();
