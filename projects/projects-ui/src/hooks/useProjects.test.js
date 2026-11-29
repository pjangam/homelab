import { describe, it, expect, vi, afterEach } from 'vitest'
import { renderHook, waitFor } from '@testing-library/react'
import { useProjects, oldestSavedAt } from './useProjects'
import { mockTracker } from '../test/mockTracker'

describe('useProjects', () => {
  afterEach(() => {
    vi.unstubAllGlobals()
  })

  it('starts in a loading state', () => {
    vi.stubGlobal('fetch', vi.fn().mockReturnValue(new Promise(() => {}))) // never resolves
    const { result } = renderHook(() => useProjects())
    expect(result.current.status).toBe('loading')
  })

  it('lists tracker/, fetches every project file and parses them', async () => {
    const fetch = mockTracker({
      'a.md': '# A project\n**Status:** Active\n\nSome text.\n',
      'b.md': '# B project\n**Status:** Backlog\n\nMore.\n',
      'README.md': '# Tracker\nNot a project.\n',
    })
    const { result } = renderHook(() => useProjects('/projects/tracker/'))

    await waitFor(() => expect(result.current.status).toBe('ready'))
    expect(fetch).toHaveBeenCalledWith('/projects/tracker/', { cache: 'no-cache' })
    expect(fetch).toHaveBeenCalledWith('/projects/tracker/a.md', { cache: 'no-cache' })
    expect(fetch).not.toHaveBeenCalledWith('/projects/tracker/README.md')
    const titles = result.current.sections.flatMap((s) => s.projects.map((p) => p.title))
    expect(titles).toEqual(['A project', 'B project'])
  })

  it('surfaces an error when the listing is not ok', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({ ok: false, status: 404 }))
    const { result } = renderHook(() => useProjects())

    await waitFor(() => expect(result.current.status).toBe('error'))
    expect(result.current.error).toBeInstanceOf(Error)
  })

  it('surfaces an error when one project file fails', async () => {
    const fetch = mockTracker({ 'a.md': '# A\n' })
    fetch.mockImplementationOnce(() =>
      Promise.resolve({ ok: true, json: () => Promise.resolve([{ name: 'gone.md', type: 'file' }]) }),
    )
    const { result } = renderHook(() => useProjects('/t/'))

    await waitFor(() => expect(result.current.status).toBe('error'))
  })

  it('surfaces an error when fetch itself rejects', async () => {
    vi.stubGlobal('fetch', vi.fn().mockRejectedValue(new Error('network down')))
    const { result } = renderHook(() => useProjects())

    await waitFor(() => expect(result.current.status).toBe('error'))
    expect(result.current.error.message).toBe('network down')
  })

  it('reports no saved copy when every response was live', async () => {
    mockTracker({ 'a.md': '# A\n**Status:** Active\n' })
    const { result } = renderHook(() => useProjects('/t/'))

    await waitFor(() => expect(result.current.status).toBe('ready'))
    expect(result.current.savedAt).toBeNull()
  })

  it('reports the oldest saved copy when the service worker answered offline', async () => {
    mockTracker(
      { 'a.md': '# A\n**Status:** Active\n', 'b.md': '# B\n**Status:** Active\n' },
      { '': '2026-11-29T08:00:00.000Z', 'a.md': '2026-11-28T10:30:00.000Z' },
    )
    const { result } = renderHook(() => useProjects('/t/'))

    await waitFor(() => expect(result.current.status).toBe('ready'))
    expect(result.current.savedAt).toEqual(new Date('2026-11-28T10:30:00.000Z'))
    expect(result.current.sections.flatMap((s) => s.projects.map((p) => p.title))).toEqual(['A', 'B'])
  })
})

describe('oldestSavedAt', () => {
  it('is null when nothing came from the saved copy', () => {
    expect(oldestSavedAt([{ savedAt: null }, { savedAt: null }])).toBeNull()
  })

  it('picks the oldest stamp and ignores live responses', () => {
    const old = new Date('2026-11-01T00:00:00Z')
    expect(oldestSavedAt([{ savedAt: null }, { savedAt: new Date('2026-11-20T00:00:00Z') }, { savedAt: old }])).toBe(old)
  })

  it('still reports offline when a stamp is unreadable', () => {
    const result = oldestSavedAt([{ savedAt: new Date('2026-11-20T00:00:00Z') }, { savedAt: new Date('') }])
    expect(isNaN(result)).toBe(true)
  })
})
