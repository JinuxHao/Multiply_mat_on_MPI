"""比较有转置和无转置时的串行比例。"""

import matplotlib.pyplot as plt
from matplotlib.ticker import PercentFormatter

from tools.common import OUTPUT_DIR, TRANSPOSE_MODES, load_results, setup_plotting



LINE_STYLES = {'有转置': 'ro-', '无转置': 'bo--'}


if __name__ == '__main__':
    setup_plotting()
    df_serial = load_results(TRANSPOSE_MODES, ['average_total_seconds', 'average_transpose_seconds', 'average_multiply_only_seconds'])
    # 实测 串行 占比。
    df_serial['serial_ratio'] = 1 - (df_serial['average_multiply_only_seconds']+df_serial['average_transpose_seconds']) / df_serial['average_total_seconds']
    
    df_parallel = df_serial.pivot(index='id', columns='label', values='serial_ratio')
    df_parallel = df_parallel.reindex(columns=list(TRANSPOSE_MODES))
    df_parallel = df_parallel.sort_index(key=lambda ids: ids.astype(int))
    df_parallel = df_parallel.rename(columns=TRANSPOSE_MODES) # 按转置模式显示图例

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    fig, ax = plt.subplots(figsize=(12, 6), constrained_layout=True)
    df_parallel.plot(ax=ax, style=LINE_STYLES, xlabel='矩阵 ID', ylabel='串行比例 f')
    ax.set_xticks(range(len(df_parallel)), df_parallel.index)
    ax.yaxis.set_major_formatter(PercentFormatter(xmax=1)) # 显示为百分比
    ax.spines[['top', 'right']].set_visible(False) # 隐藏顶部和右侧边框
    ax.grid(axis='y', linestyle='--', alpha=0.4)
    ax.legend(title='转置模式', loc='best')
    fig.suptitle('有转置与无转置的串行比例对比')

    # 标注数值
    for mode in df_parallel: #type: ignore 
        for i, ratio in enumerate(df_parallel[mode]):
            ax.annotate(f'{ratio:.2%}', (i, ratio), textcoords="offset points", xytext=(0, 5), ha='center', fontsize=8)
    
    fig.savefig(OUTPUT_DIR / 'serial_ratio.pdf', bbox_inches='tight')
    plt.show()


