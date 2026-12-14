// Hlidskjalf records from a mic that is not the Bluetooth headset, and lets go of what it only borrowed (plan 353).
import { describe, expect, test } from 'bun:test';
import { openMic, pickMic } from '../src/services/mic';

const d = (deviceId: string, label: string) => ({ kind: 'audioinput', deviceId, label });

describe('pickMic', () => {
  test('the built-in mic beats the headset', () => {
    expect(pickMic([d('default', 'Default'), d('bt', 'Headset (Bluetooth)'), d('in', 'Built-in Audio')])).toBe('in');
  });
  test('the headset is used only when it is the only one', () => {
    expect(pickMic([d('bt', 'AirPods')])).toBe('bt');
  });
  test('blank labels choose nothing', () => {
    expect(pickMic([d('x', '')])).toBe('');
  });
});

describe('openMic', () => {
  test('a first ask is released before the chosen mic opens', async () => {
    const calls: unknown[] = [];
    let stopped = 0;
    let allowed = false;
    const media = {
      enumerateDevices: async () => (allowed ? [d('bt', 'Hands-Free'), d('usb', 'USB mic')] : [d('', '')]),
      getUserMedia: async (c: MediaStreamConstraints) => {
        calls.push(c.audio);
        allowed = true;
        return { getTracks: () => [{ stop: () => { stopped += 1; } }] } as unknown as MediaStream;
      },
    } as unknown as MediaDevices;
    await openMic(media);
    expect(stopped).toBe(1);
    expect(calls).toEqual([true, { deviceId: { exact: 'usb' } }]);
  });
});
