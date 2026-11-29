// Open items: each entry's "#### Open items" checklist (see parseProjects),
// shown first in that project's detail. (The panel that gathered every
// project's items above the panes was removed on 2026-11-29, user's call.)

function ItemText({ item }) {
  return (
    <>
      {item.when && <span className="open-item-when">{item.when}</span>}
      {/* Inline html from this repo's own PROJECTS.md - trusted, see ProjectDetail. */}
      <span className="open-item-text" dangerouslySetInnerHTML={{ __html: item.html }} />
    </>
  )
}

// The checklist at the top of one project's detail.
export function ProjectOpenItems({ items }) {
  if (!items?.length) return null
  return (
    <section className="open-items project-open-items" aria-label="Open items">
      <h3>Open items</h3>
      <ul>
        {items.map((item, i) => (
          <li key={i} className={item.done ? 'open-item done' : 'open-item'}>
            <span className="owner-tag" data-owner={item.owner?.toLowerCase() ?? 'none'}>
              {item.owner ?? '—'}
            </span>
            <ItemText item={item} />
          </li>
        ))}
      </ul>
    </section>
  )
}
