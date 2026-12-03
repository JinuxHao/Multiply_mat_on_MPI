"""整理9个批次矩阵的规模和计算量"""

import pandas as pd

from tools.common import ANALYZE_DIR, OUTPUT_DIR
from tools.df2Tex import to_tex

# 矩阵尺寸文件路径
CASE_PATH = ANALYZE_DIR.parent / 'matrices' / 'cases.csv'

# 读取矩阵尺寸数据
df_cases = pd.read_csv(CASE_PATH, dtype={'id': str})

# 删除seed A B列
df_cases = df_cases.drop(columns=['seed', 'A', 'B'])

# 计算每个矩阵的乘加运算量 mkn，并将其转换为以10^9为单位
df_cases['mkn(×1e9)'] = df_cases['m'] * df_cases['k'] * df_cases['n'] / 1e9

# 将结果保存到新的CSV文件中
# OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
# output_path = OUTPUT_DIR / 'cases_summary.csv'
# df_cases.to_csv(output_path, index=False, float_format='%.6f')

# 将df输出到LaTeX表格
output_tex_path = OUTPUT_DIR / 'cases_summary.tex'
to_tex(df_cases, output_tex_path)
