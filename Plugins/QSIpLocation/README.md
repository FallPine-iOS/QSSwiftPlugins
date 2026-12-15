# QSIpLocation

通过当前网络的出口 IP 查询大致地理位置。使用系统 URLSession 和 UserDefaults，无第三方依赖，无需设备定位权限。结果可能反映代理或 VPN 的出口位置。

## 安装与迁移

仅支持 Swift Package Manager。使用 Swift tools 5.9 及以上版本，支持 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1 及以上系统。

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择本目录，给应用 Target 添加同名产品。也可以添加远程仓库 `https://github.com/FallPine-iOS/QSIpLocation-SPM.git`，选择 `1.0.1` 或更高版本。

从 CocoaPods 版迁移时，请先移除旧的同名依赖。将闭包调用改为在异步上下文中使用 `await`。模型已改为只读结构体。

## 查询

```swift
import QSIpLocation

func loadLocation() async {
    guard let location = await QSIpLocation.getIpLocation() else {
        print("暂时无法获取 IP 信息")
        return
    }
    print(location.ip ?? "")
    print(location.countryName ?? "未知国家", location.cityName ?? "未知城市")
}
```

仅查询当前出口 IP。同一进程内的并发调用共享一次查询，完成后释放任务。缓存未命中时按下表顺序发送 GET 请求。

| 顺序 | 地址 |
| --- | --- |
| 1 | `https://free.freeipapi.com/api/json/` |
| 2 | `https://ipinfo.io/json` |
| 3 | `https://ipv4-check-perf.radar.cloudflare.com/api/info` |
| 4 | `https://ipapi.co/json/` |
| 5 | `http://ip-api.com/json/` |

只接受 HTTP 200、JSON 对象和合法的 IPv4 或 IPv6 地址。拒绝带区域标识的 IPv6 地址。仅有 IP 也视为成功，立即停止查询。遇到网络错误、超时、无效响应或非法 IP 时切换到下一项，全部失败返回 `nil`。

每个请求的 `URLRequest.timeoutInterval` 为 30 秒，接收新数据后重新计时。URLSession 对等待首批数据和接收后续数据采用同一个超时设置，和 Flutter 版 Dio 分别计算连接与接收时间的行为有差异。整轮查询不设额外截止时间。

每个实际访问的服务都能看到网络出口 IP。最后一个接口采用明文 HTTP，宿主的 ATS 策略可能阻止请求。插件不会修改宿主的网络安全配置。

## 数据模型

`QSIpLocationModel` 遵循 `Codable` 和 `Sendable`。查询成功时 IP 已通过校验，其他信息依赖服务实际返回的内容。

| 属性 | 类型 | 含义 |
| --- | --- | --- |
| `ip` | `String?` | 公网 IP |
| `countryName`、`countryCode` | `String?` | 国家名称、代码 |
| `regionName`、`regionCode` | `String?` | 省、州等地区名称、代码 |
| `cityName`、`cityCode` | `String?` | 城市名称、代码 |
| `timezone` | `String?` | 时区 |
| `lat`、`lon` | `Double?` | 纬度、经度 |

可通过 `JSONDecoder` 直接解析不同服务的字段别名。IP 依次取 `query`、`ip`、`ipAddress`、`clientIp`。

从 `1.0.1` 开始，网络响应和已有缓存按同一规则解析国家字段。优先保留服务返回的国家全名。只有有效两位代码时，使用系统英文地区名称补全 `countryName`，例如 `US` 对应 `United States`。`countryCode` 只保留有效的大写两位代码。仅有全名时，代码为 `nil`。读取旧缓存不会重置有效期。

经纬度支持数字及数字字符串。恰有两项的 `loc` 会覆盖单独的经纬度，无法解析的分量为 `nil`。单独构造和解码模型允许缺失 IP。使用 `JSONEncoder` 编码时输出上述 10 个键，空值保留为 `null`。

## 缓存与测试

- 成功结果和毫秒时间戳保存在 UserDefaults 中，有效期为 24 小时。切换网络后仍可能读到此前的结果。无强制刷新或清除缓存接口。
- 忽略过期、损坏、IP 无效、缺少时间戳和时间戳在未来的缓存。写入失败仍返回当次网络结果。
- 旧 Swift 版秒级时间戳会失效，首次查询将重新获取数据。查询时清理历史原生缓存键，保留 Flutter 默认的 `flutter.` 前缀空间。
- 在本目录执行 `swift test` 运行离线测试。网络请求由测试会话拦截，缓存使用独立的 UserDefaults 域。

本插件采用 [MIT 许可证](LICENSE)。[隐私清单](Sources/QSIpLocation/PrivacyInfo.xcprivacy) 声明了 UserDefaults 的用途。
