# TiebaX

第三方百度贴吧 iOS 客户端。界面为简体中文，未登录也可以浏览。

- 最低系统：iOS 18
- Bundle ID：`com.noneedtobesad7.tiebax`
- 许可证：GPL-3.0

## 功能

- 首页推荐与关注时间线、热榜、吧页、帖子（含楼中楼）、用户页
- 未登录也可在本机关注贴吧；登录后尝试同步账号关注
- 应用内登录百度账号，登录状态保存在 Keychain
- 搜索贴吧与帖子，搜索结果可显示图片，本机保存搜索历史
- 全屏看图 / 动图 / 视频
- 本地收藏归档、阅读历史
- 本地屏蔽贴吧、关键词、用户

游客浏览不需要登录。

## 安装

到 [Releases](https://github.com/noneedtobesad7-sketch/TiebaX/releases) 下载 IPA，用 SideStore 或 LiveContainer 导入并签名。未签名 IPA 不能直接安装。

## 构建

```bash
xcodegen generate
xcodebuild -project TiebaX.xcodeproj -scheme TiebaX -sdk iphoneos -configuration Release build CODE_SIGNING_ALLOWED=NO
```

GitHub Actions 使用 `xcode-27` runner 生成未签名 IPA。

## 搜索为何不会沿用旧客户端的闪退

实测搜索接口里，`media` 经常是 `null`，`tid` 是字符串而 `pid` 是数字，标题带 `<em>`，吧搜索的精确匹配是对象、模糊匹配是数组。TiebaX 全部按容错方式读取，缺字段就跳过，不强制解包。

## 致谢

协议与实现参考了这些项目，特此致谢：

- [toamdou/TiebaLite-IOS](https://github.com/toamdou/TiebaLite-IOS)（GPL-3.0）
- [infinityf4p/TiebaPure-iOS](https://github.com/infinityf4p/TiebaPure-iOS)（GPL-3.0）
- [HuanCheng65/TiebaLite](https://github.com/HuanCheng65/TiebaLite)（GPL-3.0）
- [lumina37/aiotieba](https://github.com/lumina37/aiotieba)
- [n0099/tbclient.protobuf](https://github.com/n0099/tbclient.protobuf)

## 免责声明

本项目与百度官方无关，仅供学习交流。贴吧数据版权归百度所有。
