/** 首包等待上限：连接、服务端排队和大曲库预填充都可能超过十几秒，10 秒过于激进 */
export const LLM_FIRST_RESPONSE_TIMEOUT_MS: number = 45000;
/** 流式回包开始后，相邻数据块的最大间隔：超过即视为无进展，直接切本机推荐 */
export const LLM_STALL_TIMEOUT_MS: number = 20000;
export const LLM_STALL_FLAG: string = '[LLM_STALL]';

/**
 * LLM 活动守卫：正文或思考任一有增量就刷新活动时间戳（等价于 CAS 活动位）。
 * 首包阶段按 firstResponseTimeoutMs 等待（覆盖连接与长提示词预填充），
 * 收到第一块数据后改为 timeoutMs 的流式间隔；每次 bind（含重试）都会重新计时。
 * 超时后调用 abortHandler 取消当前 HTTP 请求，由上层直接切本机推荐。
 */
export class MusicLlmGuard {
  stalled: boolean = false;
  readonly stallPromise: Promise<void>;
  private finished: boolean = false;
  private pollTimer: number = -1;
  private lastActivityMs: number = 0;
  private receivedData: boolean = false;
  private abortHandler: (() => void) | undefined = undefined;
  private stallResolver: (() => void) | undefined = undefined;
  private readonly timeoutMs: number;
  private readonly firstResponseTimeoutMs: number;
  private readonly pollIntervalMs: number;
  private readonly onStall: (() => void) | undefined = undefined;

  constructor(timeoutMs: number = LLM_STALL_TIMEOUT_MS, onStall?: () => void,
    firstResponseTimeoutMs: number = LLM_FIRST_RESPONSE_TIMEOUT_MS) {
    this.timeoutMs = timeoutMs;
    this.firstResponseTimeoutMs = firstResponseTimeoutMs;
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
    this.receivedData = true;
    this.lastActivityMs = Date.now();
  }

  /** 绑定取消回调；每次绑定（含换请求方式重试）都重新计时，首包重新走长窗口 */
  bind(abortHandler: () => void): void {
    this.abortHandler = abortHandler;
    if (this.finished || this.stalled) {
      return;
    }
    this.receivedData = false;
    this.lastActivityMs = Date.now();
    if (this.pollTimer !== -1) {
      return;
    }
    this.pollTimer = setInterval(() => {
      if (this.finished || this.stalled) {
        return;
      }
      const limit = this.receivedData ? this.timeoutMs : this.firstResponseTimeoutMs;
      if (Date.now() - this.lastActivityMs < limit) {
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
