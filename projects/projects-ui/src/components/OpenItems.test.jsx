import { describe, it, expect } from 'vitest'
import { render, screen, within } from '@testing-library/react'
import { ProjectOpenItems } from './OpenItems'

const item = (owner, html, extra = {}) => ({ owner, when: null, done: false, html, ...extra })

const diwali = {
  id: 'diwali',
  title: 'Diwali lights',
  priority: 'P1',
  openItems: [
    item('Claude', 'update hardware.md'),
    item('Pramod', 'cover the boxes'),
    item('Together', 'tune the mic', { when: '04 Nov 21:00' }),
    item('Pramod', 'already done', { done: true }),
  ],
}
describe('ProjectOpenItems', () => {
  it('lists every item with its owner, done ones included', () => {
    render(<ProjectOpenItems items={diwali.openItems} />)
    const list = screen.getByRole('region', { name: 'Open items' })
    expect(within(list).getAllByRole('listitem')).toHaveLength(4)
    expect(within(list).getAllByText('Pramod')).toHaveLength(2)
  })

  it('renders nothing for an entry without a checklist', () => {
    const { container } = render(<ProjectOpenItems items={[]} />)
    expect(container).toBeEmptyDOMElement()
  })
})
