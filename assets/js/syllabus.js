// Kurs dasturi (kabinet va dars sahifasi uchun umumiy)
import { esc, fmtDuration, ICON_CHECK } from './app.js';

export const ICONS = {
  lock: '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>',
  play: '<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>',
  quiz: '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M9 11l3 3 8-8"/><path d="M20 12v7a2 2 0 01-2 2H6a2 2 0 01-2-2V5a2 2 0 012-2h9"/></svg>',
};

export function itemHref(slug, it) {
  return `/oqish/?c=${encodeURIComponent(slug)}&${it.item_type === 'quiz' ? 'test' : 'dars'}=${it.item_id}`;
}

export function statusIcon(it) {
  if (it.status === 'completed' || it.status === 'passed') return `<span class="st done" aria-hidden="true">${ICON_CHECK.replace(/16/g, '12')}</span>`;
  if (it.status === 'locked') return `<span class="st locked" aria-hidden="true">${ICONS.lock}</span>`;
  if (it.status === 'failed') return '<span class="st fail" aria-hidden="true">!</span>';
  if (it.status === 'in_progress') return `<span class="st prog" aria-hidden="true">${ICONS.play}</span>`;
  return `<span class="st open" aria-hidden="true">${it.item_type === 'quiz' ? ICONS.quiz : ICONS.play}</span>`;
}

export function statusText(it) {
  return ({ completed: 'Tugallangan', passed: 'Tugallangan', in_progress: 'Davom etmoqda', available: 'Ochiq', failed: 'Qayta topshiring', preview: 'Bepul', locked: 'Yopiq' })[it.status] || '';
}
const STATUS_CLS = { completed: 'done', passed: 'done', in_progress: 'prog', available: 'open', preview: 'open', failed: 'fail', locked: 'locked' };

/** Mavzular bo'yicha yig'iladigan dastur. currentId — joriy element. */
export function syllabusHTML(course, items, currentId) {
  const mods = [];
  for (const it of items) {
    let m = mods.find((x) => x.id === it.module_id);
    if (!m) { m = { id: it.module_id, title: it.module_title, no: it.module_no, items: [] }; mods.push(m); }
    m.items.push(it);
  }
  // Ochilish sharti faqat navbatdagi yopiq element yonida — har qatorda takrorlanmaydi
  const firstLocked = items.find((i) => i.status === 'locked')?.item_id;
  return mods.map((m) => {
    const done = m.items.filter((i) => ['completed', 'passed'].includes(i.status)).length;
    const hasCurrent = m.items.some((i) => i.item_id === currentId);
    const open = hasCurrent || (!currentId && m.items.some((i) => ['available', 'in_progress', 'failed'].includes(i.status)));
    return `<details class="syl-mod" ${open ? 'open' : ''}>
      <summary><span>${esc(m.title)}</span><span class="muted small">${done}/${m.items.length}</span></summary>
      <ul>${m.items.map((it) => {
        const can = it.status !== 'locked';
        const inner = `${statusIcon(it)}
          <span class="t">${it.item_type === 'lesson' ? `<span class="muted small">${it.item_no}.</span> ` : ''}${esc(it.title)}
            <span class="why st-${STATUS_CLS[it.status] || 'open'}">${statusText(it)}${it.item_id === firstLocked && it.lock_reason ? ` · ${esc(it.lock_reason)}` : ''}</span></span>
          ${it.duration_sec ? `<span class="muted small nowrap">${fmtDuration(it.duration_sec)}</span>` : it.item_type === 'quiz' ? '<span class="muted small">test</span>' : ''}`;
        return `<li class="${it.item_id === currentId ? 'cur' : ''}">${can
          ? `<a href="${itemHref(course.slug, it)}" ${it.item_id === currentId ? 'aria-current="true"' : ''}>${inner}</a>`
          : `<div class="lk" aria-disabled="true">${inner}</div>`}</li>`;
      }).join('')}</ul>
    </details>`;
  }).join('');
}

