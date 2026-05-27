# FPGA 工程目录与脚本使用说明

这套构建脚本故意拆成两层：公共脚本库和具体工程目录。这样做的目的是让常用流程统一维护，同时允许单个工程保留自己的配置和特殊处理。

## 1. 推荐目录结构

推荐把公共脚本库和工程目录放在同一级：

```text
00_XWZQ_MDU/
  fpga_build/              # 公共脚本库
    Makefile.inc
    scripts/
    sim/
    docs/

  XWZQ_SMU_MDU_Test/       # 具体 FPGA 工程
    Makefile
    config.mk
    config.local.mk
    hdl/
    ip/
    component/
    constraint/
    sim/
    outbin/
    prj_libero/
```

工程目录中的 `Makefile` 通过相对路径引用公共脚本库：

```make
INFRA_DIR ?= ../fpga_build

include $(INFRA_DIR)/Makefile.inc
```

因此，只要保持 `fpga_build/` 和工程目录同级，通常不需要修改 `Makefile`。

## 2. 公共脚本库

`fpga_build/` 是公共脚本库，主要包含：

- `Makefile.inc`：统一的 make 目标入口。
- `scripts/`：Libero Tcl 脚本，包括建工程、综合、布局布线、时序、生成编程文件、导出文件等。
- `sim/`：仿真相关公共脚本。
- `docs/`：说明文档。

常用目标：

```powershell
make lb_prj       # 创建/刷新 Libero 工程
make lb_syn       # 综合
make lb_pr        # Place and Route
make lb_timing    # Verify Timing
make lb_pg        # Generate Programming Data/File
make lb_export    # 导出 STP/PPD/DAT/JOB
make lb_all       # 按上述分步流程完整执行
make lb_gui       # 打开 Libero GUI
make clean        # 清理临时日志和 .build
make cleanall     # 删除 prj_libero，但保留 outbin
```

## 3. 工程目录

每个具体 FPGA 工程自己维护以下内容：

- `Makefile`：引用公共脚本库。
- `config.mk`：工程配置，建议提交到版本库。
- `config.local.mk`：本机工具路径配置，不建议提交。
- `hdl/`：工程 HDL 源码。
- `constraint/`：约束文件，例如 `user.sdc` 和 `io/user.pdc`。
- `component/`：Libero IP 组件，常见路径是 `component/work/`。
- `ip/`：可选 IP 目录。如果和 `component/work/` 内容重复，应在 `config.mk` 里关闭扫描，避免重复导入。
- `outbin/`：导出的 bitstream 和 programming job。
- `prj_libero/`：脚本生成的 Libero 工程。

## 4. 同事拿到工程后需要修改什么

同事拿到工程后，通常只需要改本机工具路径。

第一步，进入工程目录：

```powershell
cd D:\your_path\00_XWZQ_MDU\XWZQ_SMU_MDU_Test
```

第二步，复制本机配置模板：

```powershell
copy config.local.mk.example config.local.mk
```

第三步，编辑 `config.local.mk`，把路径改成本机安装路径：

```make
LIBERO_BASE = C:/Microchip/Libero_SoC_v2024.1
QUESTA_BASE = D:/questasim64_2021.1
```

如果只使用 Libero 构建，`QUESTA_BASE` 可以暂时不改。

第四步，检查配置：

```powershell
make info
make check
```

`make info` 里重点看：

- `INFRA_DIR` 是否指向正确的 `fpga_build`。
- `TOP_MODULE` 是否是当前工程顶层。
- `IP_DIR` 是否符合预期。
- `COMPONENT_DIR` 是否指向当前工程的 `component`。
- `CONSTR_DIR` 是否指向当前工程的 `constraint`。
- `LIBERO_READY` 是否为 `yes`。

第五步，执行构建：

```powershell
make lb_all
```

如果想分步排查问题，可以依次执行：

```powershell
make lb_prj
make lb_syn
make lb_pr
make lb_timing
make lb_pg
make lb_export
```

构建产物默认输出到：

```text
outbin/<时间戳>_libero_verilog/
```

## 5. 新工程需要修改 `config.mk` 的哪些项

新工程至少需要确认这些配置：

```make
PRJ_NAME    ?= SMU_MDU_Driver
TOP_MODULE  ?= SMU_MDU_Driver_Top
TOP_TB      ?= tb_top
VERSION     ?= 0.5.0

LIBERO_FAMILY   ?= PolarFire
LIBERO_DIE      ?= MPF300T
LIBERO_PACKAGE  ?= FCG484
LIBERO_SPEED    ?= -1
LIBERO_RANGE    ?= IND
LIBERO_VOLTAGE  ?= 1.0
LIBERO_IOSTD    ?= LVCMOS 3.3V
```

如果工程使用 `component/work/` 作为 Libero IP 来源，建议这样配置：

```make
LIBERO_COMPONENT_DIR ?= $(ROOT_DIR)/component
```

如果 `ip/` 目录里也有同一批 `.cxf`，为了避免重复导入，可以关闭 `ip/` 扫描：

```make
IP_DIR ?= $(ROOT_DIR)/ip_disabled
LIBERO_COMPONENT_DIR ?= $(ROOT_DIR)/component
```

如果工程确实只使用 `ip/` 目录，则保留默认：

```make
IP_DIR ?= $(ROOT_DIR)/ip
```

## 6. 什么时候复制公共脚本库

日常开发推荐所有工程引用同一个 `fpga_build/`：

```make
INFRA_DIR ?= ../fpga_build
```

这样公共脚本有改进时，只需要更新一处。

如果工程要发布、归档、交付或冻结版本，建议把当时使用的 `fpga_build/` 一起复制到交付包中，保证几年后重新构建时脚本版本不变。

## 7. 特殊工程如何处理

如果某个工程需要特殊流程，例如增量编译、额外导出格式、特殊约束处理，不建议直接修改公共脚本影响所有工程。

推荐顺序：

1. 优先通过 `config.mk` 增加配置项解决。
2. 如果只是多一个步骤，在工程自己的 `Makefile` 里增加本地目标。
3. 如果确实需要修改 Tcl 行为，再把对应的 Tcl 复制到工程本地 `scripts/` 目录，并让本地目标调用它。

这样公共脚本保持稳定，特殊工程也能单独演进。
