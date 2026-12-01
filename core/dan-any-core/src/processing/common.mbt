// 处理层共享定义（P4，计划 §6.5）。

///|
/// 算法标识：关系、权重信号、过滤报告的产出者必须可追溯（id + version）。
#derive(Eq, Debug)
pub(all) struct AlgorithmInfo {
  id : String
  version : String
}
