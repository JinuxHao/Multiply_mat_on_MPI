"""比较有转置和无转置时的计算耗时（转置与乘法合计）。"""

import matplotlib.pyplot as plt

from tools.common import OUTPUT_DIR, TRANSPOSE_MODES, load_times, setup_plotting



if __name__ == '__main__':
    setup_plotting()
    df_comparison = load_times(TRANSPOSE_MODES, metric='average_seconds')
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    fig, ax = plt.subplots(figsize=(12, 6), constrained_layout=True)
    df_comparison.rename(columns=TRANSPOSE_MODES) # 按转置模式显示图例
    df_comparison.plot(ax=ax, marker='o', logy=True)
    ax.set_xlabel('矩阵 ID')
    ax.set_ylabel('平均计算耗时（转置＋乘法，秒）')
    ax.set_title('转置操作对计算耗时的影响')
    ax.set_xticks(range(len(df_comparison)), df_comparison.index)
    ax.spines[['top', 'right']].set_visible(False) # 隐藏顶部和右侧边框
    ax.grid(axis='y', linestyle='--', alpha=0.4)
    ax.legend(title='转置模式')
    fig.savefig(OUTPUT_DIR / 'transpose_comparison.pdf', bbox_inches='tight')
    plt.show()


