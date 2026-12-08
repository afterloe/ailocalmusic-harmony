/** 连续 10 秒没有新的思考/正文增量就放弃当前模型请求，直接走本机推荐 */
export const LLM_STALL_TIMEOUT_MS: number = 10000;
export const LLM_STALL_FLAG: string = '[LLM_STALL]';

/**
 * LLM 活动守卫：正文或思考任一有增量就刷新活动时间戳（等价于 CAS 活动位）。
 * 连续 timeoutMs 没有新内容时调用 abortHandler 取消当前 HTTP 请求，由上层直接切本机推荐。
 * 计时从第一次 bind 开始，非流式重试共用同一个窗口，不会因为换一种请求方式重新计时。
 */
export class MusicLlmGuard {
  stalled: boolean = false;
  readonly stallPromise: Promise<void>;
  private finished: boolean = false;
  private pollTimer: number = -1;
  private lastActivityMs: number = 0;
  private abortHandler: (() => void) | undefined = undefined;
  private stallResolver: (() => void) | undefined = undefined;
  private readonly timeoutMs: number;
  private readonly pollIntervalMs: number;
  private readonly onStall: (() => void) | undefined = undefined;

  constructor(timeoutMs: number = LLM_STALL_TIMEOUT_MS, onStall?: () => void) {
    this.timeoutMs = timeoutMs;
    // 轮询比每次增量都重建定时器更轻，数据回调里只更新一个时间戳
    this.pollIntervalMs = Math.max(10, Math.min(200, Math.floor(timeoutMs / 4)));
    this.onStall = onStall;
    this.stallPromise = new Promise<void>((resolve) => {
      this.stallResolver = (): void => {
        resolve();
      };
    });
  }

  /** 正文/思考有增量时刷新活动时间戳 */
  touch(): void {
    if (this.finished || this.stalled) {
      return;
    }
    this.lastActivityMs = Date.now();
  }

  /** 绑定取消回调；只有第一次绑定会启动计时，重试不延后截止时间 */
  bind(abortHandler: () => void): void {
    this.abortHandler = abortHandler;
    if (this.finished || this.stalled || this.pollTimer !== -1) {
      return;
    }
    this.lastActivityMs = Date.now();
    this.pollTimer = setInterval(() => {
      if (this.finished || this.stalled) {
        return;
      }
      if (Date.now() - this.lastActivityMs < this.timeoutMs) {
        return;
      }
      this.stalled = true;
      if (this.onStall !== undefined) {
        this.onStall();
      }
      if (this.abortHandler !== undefined) {
        try {
          this.abortHandler();
        } catch (error) {
          // ignore abort failure
        }
      }
      if (this.stallResolver !== undefined) {
        const resolver = this.stallResolver;
        this.stallResolver = undefined;
        resolver();
      }
    }, this.pollIntervalMs);
  }

  stop(): void {
    this.finished = true;
    if (this.pollTimer !== -1) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
    this.abortHandler = undefined;
  }
}
