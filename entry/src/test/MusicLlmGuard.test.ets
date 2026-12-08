import { describe, it, expect } from '@ohos/hypium';
import { MusicLlmGuard } from '../main/ets/service/MusicLlmGuard';

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

export default function musicLlmGuardTest() {
  describe('MusicLlmGuard', () => {
    it('stalls when no content or reasoning arrives', 0, async () => {
      const guard = new MusicLlmGuard(60);
      guard.bind((): void => {
      });
      let resolved = false;
      guard.stallPromise.then(() => {
        resolved = true;
      });
      await sleep(140);
      expect(guard.stalled).assertTrue();
      expect(resolved).assertTrue();
      guard.stop();
    });

    it('stays alive while content or reasoning keeps arriving', 0, async () => {
      const guard = new MusicLlmGuard(60);
      const timer = setInterval(() => {
        guard.touch();
      }, 20);
      await sleep(160);
      clearInterval(timer);
      expect(guard.stalled).assertFalse();
      guard.stop();
    });

    it('aborts the active request when stalled', 0, async () => {
      const guard = new MusicLlmGuard(60);
      let aborted = false;
      guard.bind((): void => {
        aborted = true;
      });
      await sleep(140);
      expect(guard.stalled).assertTrue();
      expect(aborted).assertTrue();
      guard.stop();
    });

    it('does not extend the deadline when a retry binds again', 0, async () => {
      const guard = new MusicLlmGuard(80);
      guard.bind((): void => {
      });
      await sleep(50);
      guard.bind((): void => {
      });
      await sleep(80);
      expect(guard.stalled).assertTrue();
      guard.stop();
    });

    it('does not stall after stop', 0, async () => {
      const guard = new MusicLlmGuard(60);
      guard.bind((): void => {
      });
      guard.stop();
      await sleep(120);
      expect(guard.stalled).assertFalse();
    });
  });
}
