// The one place Hlidskjalf opens a microphone (plan 353). A Bluetooth headset cannot carry hi-fi sound and its own
// mic at once, so recording from it turns the operator's music into phone audio. Prefer any other input, and use
// the headset's mic only when it is the only one. The caller stops every track when the act ends.

export type MicDevice = { kind: string; deviceId: string; label: string };

const BLUETOOTH = /bluetooth|bluez|hands-?free|airpods/i;
const OWN = /built-?in|internal|usb/i;
const ALIASES = new Set(['default', 'communications']);

/** The deviceId to record from, or '' when the browser's default is the only choice (or nothing is known yet). */
export function pickMic(devices: readonly MicDevice[]): string {
  const inputs = devices.filter((d) => d.kind === 'audioinput' && d.deviceId && d.label && !ALIASES.has(d.deviceId));
  const best = inputs.find((d) => OWN.test(d.label) && !BLUETOOTH.test(d.label))
    ?? inputs.find((d) => !BLUETOOTH.test(d.label))
    ?? inputs[0];
  return best?.deviceId ?? '';
}

export async function openMic(media: MediaDevices = navigator.mediaDevices): Promise<MediaStream> {
  const list = async () => (media.enumerateDevices ? await media.enumerateDevices() : []);
  let devices = await list();
  if (!devices.some((d) => d.kind === 'audioinput' && d.label)) {
    // Labels are blank until the operator has allowed a mic once: ask, let go at once, then choose.
    const asked = await media.getUserMedia({ audio: true, video: false });
    devices = await list();
    asked.getTracks().forEach((track) => track.stop());
  }
  const id = pickMic(devices);
  return media.getUserMedia({ audio: id ? { deviceId: { exact: id } } : true, video: false });
}
