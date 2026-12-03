"""分析脚本共用的路径、绘图设置和新格式结果读取。"""

from pathlib import Path
import matplotlib.pyplot as plt
import pandas as pd
import yaml


ANALYZE_DIR = Path(__file__).resolve().parent.parent
with (ANALYZE_DIR / 'config.yaml').open(encoding='utf-8') as config_file:
    CONFIG = yaml.safe_load(config_file)

RESULT_PATH = (ANALYZE_DIR / CONFIG['result_path']).resolve()
OUTPUT_DIR = (ANALYZE_DIR / CONFIG['output_path']).resolve()
BASELINE = 'serial_entire'
MODE_NAMES = {
    'openmp12': 'OpenMP 12',
    'mpi12': 'MPI 12',
    'mpi12_omp12': 'MPI 12 × OMP 12',
}
LINE_STYLES = {
    'OpenMP 12': 'ro-',
    'MPI 12': 'go-',
    'MPI 12 × OMP 12': 'bo-',
}
TRANSPOSE_MODES = {
    'serial_entire': '有转置',
    'serial_without_T': '无转置',
}


def setup_plotting():
    plt.rcParams.update(CONFIG['plt_setting'])


def load_results(modes, columns, result_path=RESULT_PATH):
    """以目录名区分模式；CSV 内的 label/mode 可能相同，不作为模式标识。"""
    frames = []
    for mode in modes:
        path = result_path / mode / 'summary.csv'
        frame = pd.read_csv(path, usecols=['id', *columns], dtype={'id': str})
        if frame['id'].isna().any() or frame['id'].duplicated().any():
            raise ValueError(f'{path}: 矩阵 ID 缺失或重复')
        for column in columns:
            frame[column] = pd.to_numeric(frame[column], errors='raise')
            if not (frame[column].gt(0) & frame[column].lt(float('inf'))).all():
                raise ValueError(f'{path}: {column} 必须是有限的正数')
        frames.append(frame.assign(label=mode))
    return pd.concat(frames, ignore_index=True)


def load_times(modes, metric='average_total_seconds', result_path=RESULT_PATH):
    results = load_results(modes, [metric], result_path)
    times = results.pivot(index='id', columns='label', values=metric)
    return times.reindex(columns=list(modes)).sort_index(key=lambda ids: ids.astype(int))

def to_tex(df: pd.DataFrame, output_path: str | Path) -> None:
    r"""输出可用 \input 插入的 tabular 表格。"""
    table = df.to_latex(index=False, escape=True, float_format="%.6g", na_rep="--")
    path = Path(output_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(table, encoding="utf-8")
