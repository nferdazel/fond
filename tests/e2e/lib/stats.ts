export interface RequestMetric {
  name: string;
  method: string;
  url: string;
  status: number;
  durationMs: number;
  timestamp: number;
}

export class LatencyStats {
  private metrics: RequestMetric[] = [];

  record(metric: RequestMetric) {
    this.metrics.push(metric);
  }

  getMetrics(): RequestMetric[] {
    return [...this.metrics];
  }

  getSummary() {
    if (this.metrics.length === 0) {
      return {
        count: 0,
        min: 0,
        max: 0,
        avg: 0,
        p50: 0,
        p90: 0,
        p95: 0,
        p99: 0,
      };
    }

    const sorted = this.metrics.map(m => m.durationMs).sort((a, b) => a - b);
    const sum = sorted.reduce((acc, val) => acc + val, 0);
    const count = sorted.length;

    const percentile = (p: number) => {
      const idx = Math.min(Math.floor((p / 100) * count), count - 1);
      return sorted[idx];
    };

    return {
      count,
      min: sorted[0],
      max: sorted[count - 1],
      avg: Math.round((sum / count) * 100) / 100,
      p50: percentile(50),
      p90: percentile(90),
      p95: percentile(95),
      p99: percentile(99),
    };
  }

  formatTable(): string {
    const summary = this.getSummary();
    if (summary.count === 0) return 'No metrics recorded.';

    const lines: string[] = [];
    lines.push('---------------------------------------------------------');
    lines.push('  LATENCY SUMMARY (HTTP / REST Calls)                    ');
    lines.push('---------------------------------------------------------');
    lines.push(`  Total Requests : ${summary.count}`);
    lines.push(`  Min Latency    : ${summary.min.toFixed(2)} ms`);
    lines.push(`  Average        : ${summary.avg.toFixed(2)} ms`);
    lines.push(`  P50 (Median)   : ${summary.p50.toFixed(2)} ms`);
    lines.push(`  P90            : ${summary.p90.toFixed(2)} ms`);
    lines.push(`  P95            : ${summary.p95.toFixed(2)} ms`);
    lines.push(`  P99            : ${summary.p99.toFixed(2)} ms`);
    lines.push(`  Max Latency    : ${summary.max.toFixed(2)} ms`);
    lines.push('---------------------------------------------------------');
    lines.push('  SLOWEST REQUESTS TOP 5:');
    
    const slowest = [...this.metrics]
      .sort((a, b) => b.durationMs - a.durationMs)
      .slice(0, 5);

    slowest.forEach((m, idx) => {
      lines.push(
        `  ${idx + 1}. [${m.method}] ${m.url} -> ${m.status} (${m.durationMs.toFixed(2)} ms) - ${m.name}`
      );
    });
    lines.push('---------------------------------------------------------');
    return lines.join('\n');
  }
}
