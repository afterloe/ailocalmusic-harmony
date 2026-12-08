import localUnitTest from './LocalUnit.test';
import musicLlmGuardTest from './MusicLlmGuard.test';

export default function testsuite() {
  localUnitTest();
  musicLlmGuardTest();
}