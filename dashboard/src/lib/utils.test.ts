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
    const execCommand = vi.fn().mockImplementation(() => document.activeElement?.tagName === 'TEXTAREA')
    Object.defineProperty(document, 'execCommand', { configurable: true, value: execCommand })

    await expect(copyToClipboard('secret')).resolves.toBe(true)

    expect(writeText).toHaveBeenCalledWith('secret')
    expect(execCommand).toHaveBeenCalledWith('copy')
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

  it('places the fallback textarea inside the active dialog and focuses it', async () => {
    const dialog = document.createElement('div')
    dialog.setAttribute('role', 'dialog')
    const button = document.createElement('button')
    dialog.appendChild(button)
    document.body.appendChild(dialog)
    button.focus()
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: undefined,
    })
    let copiedInsideDialog = false
    Object.defineProperty(document, 'execCommand', {
      configurable: true,
      value: () => {
        copiedInsideDialog = dialog.contains(document.activeElement)
          && document.activeElement?.tagName === 'TEXTAREA'
        return copiedInsideDialog
      },
    })

    await expect(copyToClipboard('dialog-secret')).resolves.toBe(true)

    expect(copiedInsideDialog).toBe(true)
    expect(document.activeElement).toBe(button)
    dialog.remove()
  })

  it('runs the synchronous fallback before awaiting a rejected Clipboard API call', async () => {
    let rejectWrite!: (reason: Error) => void
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: { writeText: vi.fn(() => new Promise<void>((_resolve, reject) => { rejectWrite = reject })) },
    })
    let copiedValue = ''
    Object.defineProperty(document, 'execCommand', {
      configurable: true,
      value: () => {
        copiedValue = document.querySelector('textarea')?.value ?? ''
        return true
      },
    })

    const copyResult = copyToClipboard('sk-mp-full-secret')
    expect(copiedValue).toBe('sk-mp-full-secret')
    rejectWrite(new Error('clipboard denied'))
    await expect(copyResult).resolves.toBe(true)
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
