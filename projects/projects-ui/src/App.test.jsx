import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import App from './App'
import { mockTracker } from './test/mockTracker'

const FILES = {
  'robot-vacuum.md': '# Robot vacuum firmware\n**Status:** Active\n**Cost:** ₹500-800\n**Effort:** ~2 evenings\n\nInvestigating a flaky sensor.\n',
  'second.md': '# Second active thing\n**Status:** Active\n\nNothing interesting here.\n',
  'projects-ui.md': '# UI to visualize PROJECTS.md\n**Status:** Backlog\n\nWould be nice to have a dashboard.\n',
}

async function renderApp() {
  mockTracker(FILES)
  render(<App />)
  await waitFor(() => screen.getByText('Robot vacuum firmware'))
}

describe('App', () => {
  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('renders every project title grouped under its status', async () => {
    await renderApp()
    expect(screen.getByText('Robot vacuum firmware')).toBeInTheDocument()
    expect(screen.getByText('Second active thing')).toBeInTheDocument()
    expect(screen.getByText('UI to visualize PROJECTS.md')).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: /active/i })).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: /backlog ideas/i })).toBeInTheDocument()
  })

  it('filters projects by search text (title or body)', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.type(screen.getByPlaceholderText(/search/i), 'flaky sensor')

    expect(screen.getByText('Robot vacuum firmware')).toBeInTheDocument()
    expect(screen.queryByText('Second active thing')).not.toBeInTheDocument()
    expect(screen.queryByText('UI to visualize PROJECTS.md')).not.toBeInTheDocument()
  })

  it('hides a status section entirely when its chip is toggled off', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.click(screen.getByRole('button', { name: /backlog ideas/i }))

    expect(screen.queryByText('UI to visualize PROJECTS.md')).not.toBeInTheDocument()
    expect(screen.getByText('Robot vacuum firmware')).toBeInTheDocument()
  })

  it('lists titles only, with no project body until one is picked', async () => {
    await renderApp()
    expect(screen.queryByText(/flaky sensor/)).not.toBeInTheDocument()
    expect(screen.getByText(/pick a project/i)).toBeInTheDocument()
  })

  it('shows the picked project in the detail pane and marks it in the list', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.click(screen.getByRole('button', { name: 'Robot vacuum firmware' }))

    const detail = screen.getByRole('main')
    expect(within(detail).getByRole('heading', { name: 'Robot vacuum firmware' })).toBeInTheDocument()
    expect(within(detail).getByText(/flaky sensor/)).toBeInTheDocument()
    expect(within(detail).getByText(/active/i)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Robot vacuum firmware' })).toHaveAttribute('aria-current', 'true')
  })

  it('replaces the detail rather than stacking a second project under it', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.click(screen.getByRole('button', { name: 'Robot vacuum firmware' }))
    await user.click(screen.getByRole('button', { name: 'UI to visualize PROJECTS.md' }))

    const detail = screen.getByRole('main')
    expect(within(detail).getByText(/dashboard/)).toBeInTheDocument()
    expect(within(detail).queryByText(/flaky sensor/)).not.toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Robot vacuum firmware' })).not.toHaveAttribute('aria-current')
  })

  it('back returns to the list with nothing selected', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.click(screen.getByRole('button', { name: 'Robot vacuum firmware' }))
    await user.click(screen.getByRole('button', { name: /all projects/i }))

    expect(screen.queryByText(/flaky sensor/)).not.toBeInTheDocument()
    expect(screen.getByText(/pick a project/i)).toBeInTheDocument()
  })

  it('empties the detail pane when a filter hides the selected project', async () => {
    await renderApp()
    const user = userEvent.setup()

    await user.click(screen.getByRole('button', { name: 'UI to visualize PROJECTS.md' }))
    await user.click(screen.getByRole('button', { name: /backlog ideas/i }))

    expect(screen.queryByText(/dashboard/)).not.toBeInTheDocument()
    expect(screen.getByText(/pick a project/i)).toBeInTheDocument()
  })

  it('shows the rough budget under a selected project\'s title', async () => {
    await renderApp()
    const user = userEvent.setup()
    await user.click(screen.getByRole('button', { name: 'Robot vacuum firmware' }))
    expect(screen.getByText('₹500-800')).toBeInTheDocument()
    expect(screen.getByText('~2 evenings')).toBeInTheDocument()
  })

  it('shows an error message when the fetch fails', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ ok: false, status: 500, text: () => Promise.resolve('') }))
    render(<App />)

    await waitFor(() => expect(screen.getByText(/couldn.t load/i)).toBeInTheDocument())
  })
})

describe('App priorities', () => {
  const PRIORITISED = {
    'later.md': '# Later thing\n**Status:** Backlog\n**Priority:** P3\n\nEventually.\n',
    'urgent.md': '# Urgent thing\n**Status:** Backlog\n**Priority:** P1\n\nNow.\n',
    'finished.md': '# Finished thing\n**Status:** Done\n\nAll done.\n',
  }

  beforeEach(async () => {
    mockTracker(PRIORITISED)
    render(<App />)
    await waitFor(() => screen.getByText('Urgent thing'))
  })

  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('lists P1 above P3 within a section', () => {
    const titles = screen.getAllByRole('button', { name: /thing/ }).map((b) => b.textContent)
    expect(titles[0]).toMatch(/Urgent thing/)
    expect(titles[1]).toMatch(/Later thing/)
  })

  it('hides a priority when its chip is toggled off, leaving untagged projects alone', async () => {
    const user = userEvent.setup()
    const group = screen.getByRole('group', { name: /priority/i })

    await user.click(within(group).getByRole('button', { name: 'P3' }))

    expect(screen.queryByText('Later thing')).not.toBeInTheDocument()
    expect(screen.getByText('Urgent thing')).toBeInTheDocument()
    expect(screen.getByText('Finished thing')).toBeInTheDocument()
  })

  it('shows no saved-copy banner when the tracker loaded live', async () => {
    await renderApp()
    expect(screen.queryByText(/showing saved copy/i)).not.toBeInTheDocument()
  })

  it('shows when the saved copy is from when xero was unreachable', async () => {
    const savedAt = new Date(2026, 10, 28, 9, 5) // local time, as the banner shows it
    mockTracker(FILES, { 'second.md': savedAt.toISOString() })
    render(<App />)

    expect(await screen.findByRole('status')).toHaveTextContent('Showing saved copy from 28 Nov 09:05')
    expect(screen.getByText('Robot vacuum firmware')).toBeInTheDocument()
  })
})
