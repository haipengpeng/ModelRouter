import { afterEach, describe, expect, it, vi } from 'vitest'

vi.mock('@/lib/mock-mode', () => ({
  isMockMode: false,
  mockDelay: <T>(value: T) => Promise.resolve(value),
}))

import { settingsService } from './settings.service'

afterEach(() => {
  vi.unstubAllGlobals()
})

describe('settings service', () => {
  it('updates only the inference content logging setting', async () => {
    const returned = {
      inferenceContentLogging: { enabled: true },
    }
    const fetchMock = vi.fn().mockResolvedValue(Response.json(returned))
    vi.stubGlobal('fetch', fetchMock)

    await settingsService.updateInferenceContentLogging(true)

    const [path, options] = fetchMock.mock.calls[0] as [string, RequestInit]
    expect(path).toBe('/admin/settings')
    expect(options.method).toBe('PUT')
    expect(JSON.parse(String(options.body))).toEqual({
      inferenceContentLogging: { enabled: true },
    })
  })
})
