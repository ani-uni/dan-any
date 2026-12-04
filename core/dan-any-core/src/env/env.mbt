// 宿主注入的环境值：MoonBit 各目标共享，插件与 dispatch 都可读取。
// 键名与语义由调用方约定；本模块只保存原始字节，不解析、不访问平台 API。

let entries : Ref[Map[String, Bytes]] = Ref(Map([]))

pub fn set_env(key : String, value : Bytes) -> Unit {
  entries.val[key] = value
}

pub fn set_env_string(key : String, value : String) -> Unit {
  entries.val[key] = @utf8.encode(value)
}

pub fn get_env(key : String) -> Bytes? {
  entries.val.get(key)
}

pub fn get_env_string(key : String) -> String? {
  match entries.val.get(key) {
    Some(v) => {
      let r : Result[String, Error] = try Ok(@utf8.decode(v)) catch { e => Err(e) }
      match r {
        Ok(s) => Some(s)
        Err(_) => None
      }
    }
    None => None
  }
}

pub fn clear_env() -> Unit {
  entries.val = Map([])
}
