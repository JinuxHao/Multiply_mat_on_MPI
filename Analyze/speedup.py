"""以 serial_entire 的总耗时为基准，比较并行模式的总流程加速比。"""

import matplotlib.pyplot as plt
from adjustText import adjust_text

from tools.common import BASELINE, LINE_STYLES, MODE_NAMES, OUTPUT_DIR, load_times, setup_plotting


def calculate_speedup(df_times):
    df_times = df_times.rdiv(df_times[BASELINE], axis='index')
    df_times.drop(columns=BASELINE, inplace=True)
    return df_times

if __name__ == '__main__':
    setup_plotting()
    df_times = load_times([BASELINE, *MODE_NAMES])
    df_speedup = calculate_speedup(df_times)
    df_speedup.rename(columns=MODE_NAMES, inplace=True) # 按计算模式显示图例
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    fig, ax = plt.subplots(figsize=(12, 6), constrained_layout=True)
    df_speedup.plot(ax=ax, style=LINE_STYLES, xlabel='矩阵 ID', ylabel='总流程加速比')
    ax.set_xticks(range(len(df_speedup)), df_speedup.index)
    ax.grid(axis='y', linestyle='--', alpha=0.4)
    ax.spines[['top', 'right']].set_visible(False) # 隐藏顶部和右侧边框
    ax.legend(title='计算模式')
    fig.suptitle('不同计算模式的总流程加速比对比')

    # 收集全部标注，在坐标轴布局确定后统一调整位置
    texts = []
    point_x, point_y = [], []
    for mode in df_speedup:  # type: ignore
        for i, speedup in enumerate(df_speedup[mode]):
            if not 0 < speedup < float('inf'):
                continue
            texts.append(ax.text(i, speedup, f'{speedup:.2f}', ha='center', fontsize=8))
            point_x.append(i)
            point_y.append(speedup)

    fig.canvas.draw()
    adjust_text(
        texts, x=point_x, y=point_y, ax=ax,
        objects=[ax.get_legend()],
        expand=(1.15, 1.3),
        ensure_inside_axes=True,
        iter_lim=300,
        arrowprops=dict(arrowstyle='-', color='0.5', lw=0.5),
    )

    fig.savefig(OUTPUT_DIR / 'speedup.pdf', bbox_inches='tight')
    plt.show()

