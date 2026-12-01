import { afterEach, describe, expect, it, vi } from 'vitest'
import { copyToClipboard } from './utils'

const originalExecCommand = Object.getOwnPropertyDescriptor(document, 'execCommand')

afterEach(() => {
  vi.restoreAllMocks()
  if (originalExecCommand) {
    Object.defineProperty(document, 'execCommand', originalExecCommand)
  } else {
    Reflect.deleteProperty(document, 'execCommand')
  }
  Object.defineProperty(navigator, 'clipboard', {
    configurable: true,
    value: undefined,
  })
})

describe('copyToClipboard', () => {
  it('uses the Clipboard API when it succeeds', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined)
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: { writeText },
    })
    const execCommand = vi.fn().mockReturnValue(true)
    Object.defineProperty(document, 'execCommand', { configurable: true, value: execCommand })

    await expect(copyToClipboard('secret')).resolves.toBe(true)

    expect(writeText).toHaveBeenCalledWith('secret')
    expect(execCommand).not.toHaveBeenCalled()
  })

  it('falls back to a textarea when the Clipboard API rejects', async () => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: { writeText: vi.fn().mockRejectedValue(new Error('denied')) },
    })
    let copiedValue = ''
    Object.defineProperty(document, 'execCommand', {
      configurable: true,
      value: (command: string) => {
        const textarea = document.querySelector('textarea')
        copiedValue = textarea?.value ?? ''
        expect(command).toBe('copy')
        return true
      },
    })

    await expect(copyToClipboard('api-key')).resolves.toBe(true)

    expect(copiedValue).toBe('api-key')
    expect(document.querySelector('textarea')).toBeNull()
  })

  it('returns false and removes the fallback textarea when copying fails', async () => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: undefined,
    })
    Object.defineProperty(document, 'execCommand', {
      configurable: true,
      value: () => false,
    })

    await expect(copyToClipboard('api-key')).resolves.toBe(false)

    expect(document.querySelector('textarea')).toBeNull()
  })
})
