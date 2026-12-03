"""以 serial_entire 为串行基线，对比各模式的平均总耗时。"""

import matplotlib.pyplot as plt

from tools.common import BASELINE, MODE_NAMES, OUTPUT_DIR, load_times, setup_plotting
from tools.df2Tex import to_tex


SCALES = {3: '百级', 4: '千级', 5: '万级'}
TABLE_COLUMNS = {BASELINE: '串行', **MODE_NAMES}


if __name__ == '__main__':
    setup_plotting()
    df_times = load_times(TABLE_COLUMNS)

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    # df_times.to_csv(OUTPUT_DIR / 'average_time.csv', float_format='%.9g')
    df_table = df_times.rename(columns=TABLE_COLUMNS)
    to_tex(df_table.reset_index(names='编号'), OUTPUT_DIR / 'average_time.tex')

    df_parallel = df_times.drop(columns=BASELINE).rename(columns=MODE_NAMES)
    fig, axes = plt.subplots(1, len(SCALES), figsize=(12, 6), squeeze=False, constrained_layout=True)
    for ax, (digits, title) in zip(axes[0], SCALES.items()):
        df_scale = df_parallel.loc[df_parallel.index.str.len() == digits]
        if not df_scale.empty:
            df_scale.plot(ax=ax, marker='o', logy=True, title=title, xlabel='')
            ax.set_xticks(range(len(df_scale)), df_scale.index)
            ax.legend(title='计算模式')
        ax.grid(axis='y', linestyle='--', alpha=0.4)

    fig.suptitle('不同计算模式的平均总耗时对比')
    fig.supxlabel('矩阵 ID')
    fig.supylabel('平均总耗时（秒）')
    fig.savefig(OUTPUT_DIR / 'time_comparison.pdf', bbox_inches='tight')
    plt.show()
