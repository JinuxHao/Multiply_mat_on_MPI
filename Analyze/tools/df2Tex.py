"""将 DataFrame 转换为 LaTeX 表格，输出到 tex 文件。"""

from pathlib import Path
import pandas as pd


def to_tex(df: pd.DataFrame, output_path: str | Path) -> None:
    r"""输出可用 \input 插入的 tabular 表格。"""
    table = df.to_latex(index=False, escape=True, float_format="%.6g", na_rep="--")
    path = Path(output_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(table, encoding="utf-8")
