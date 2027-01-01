<p align="center">
  <img src="docs/AppIcon-512.png" width="160" alt="TiebaX 图标">
</p>

# TiebaX

TiebaX 是按 X 的浏览方式来做的第三方百度贴吧 iOS 客户端。仓库发布未签名 IPA，可用 LiveContainer 或 SideStore 安装。

- 最低系统：iOS 18
- Bundle ID：`com.noneedtobesad7.tiebax`
- 当前开发版本：0.4.6
- 许可证：GPL-3.0

应用图标来自用户自己的手绘稿。

## 功能

下面按 v0.4.6 代码里已经接上的能力来写。标了「部分完成」的项目能用，但范围或验收还不完整。

- 未登录也可以浏览首页推荐、吧页、帖子楼层、楼中楼和用户页。
- 首页和吧页使用接近 X 的时间线：头像、作者、吧名、相对时间、标题、摘要和多图。
- 底栏是首页、搜索、通知、私信、我的。搜索页合并了热议、热门吧和吧分类，点搜索框进入搜索。
- 搜索、通知和私信左上角是头像，点按打开侧栏。
- 「我的」里分开进入「我的收藏」和「我的时间线」，两页各自搜索。两页顶部都可以清空，清空前会确认。
- 「我的」里的「清理缓存」只清图片、视频和网络缓存，不清收藏、阅读历史、设置和登录。
- 搜索贴吧和帖子。最近搜索保存在本机：横向吧卡片、文字记录、填入箭头，可删单条或清空。帖子结果使用完整时间线行并显示图片。
- 时间线和帖子详情的操作栏是评论、转发、点赞、收藏、分享。评论打开回复页，可以写回复并发布。转发只显示数量，不能点。点赞和收藏在列表里可以直接点，点赞和收藏会先改界面，失败再改回来。🔖 把帖子收藏到本机，并离线保存楼层文字和媒体。收藏过程不显示进度。再点书签并确认后会取消收藏并删除存档。
- 帖子和楼中楼里的贴吧表情会显示成图片，并和前后文字排在同一行。
- 时间线里点标题、正文或空白处进入帖子，点图片直接打开看图。从图片上开始滑动只会滚动，不会打开看图。
- 吧页顶部单独列出置顶帖，可以收起。吧页分栏有全部、精品和热门。热门显示这个吧自己的热门帖；没有单独热门列表时会说明，不会改用普通列表。
- 向下滑动列表时，底栏会收成左下角的当前图标；向上滑动或点这个按钮会展开。
- 帖子页标出楼主，可切换「只看楼主」。点楼层或回复数进入楼层详情，再按页看完全部楼中楼。楼中楼下方显示点赞数和回复按钮。
- 首页、吧页、搜索、通知和私信向下滑动时会收起顶栏，向上滑动或回到顶部时再显示。
- 长按楼层、楼中楼和主楼可以复制、选择文本、回复、复制链接、分享或屏蔽作者。
- 未登录也能看到私信页的完整界面。示例对话只存在本机，发送前会要求登录。
- 首页刷新、继续加载和新帖胶囊只追加帖子，不会替换当前列表。新帖胶囊停在首页分栏下方，顶栏收起时一起隐藏。冷启动会先恢复上次的首页列表。
- 未登录也能在本机关注贴吧。首页「关注」会汇总这些吧的新帖。
- 可在本机屏蔽贴吧、关键词和用户，规则作用到首页、热榜、搜索、吧页和楼层。
- 图片查看支持缩放、左右切换、下滑关闭、GIF/WebP 动画、长图滚动、视频播放，以及保存到相册。
- 可选登录百度账号。登录走应用内网页，BDUSS 和 STOKEN 存在 Keychain。游客浏览不依赖登录。

### 部分完成

- 登录后会尝试读取账号资料，并同步账号里关注的吧。同步失败时，本机关注仍会保留。真机登录还没有完整验收。
- 登录后可以签到。「我的」里的回复消息仍是简单列表。
- 私信页会连接贴吧私信通道，尝试同步会话、发送文字并标记已读。这套通道还没有用真实账号验收。图片私信、群聊和从用户页发起新会话这一版没有做。
- 首页「关注」目前汇总最多 8 个已关注吧的第一页帖子。
- 离线存档最多保存前 30 页楼层；楼中楼目前补拉第一页。
- 把 GIF 存到相册时，系统可能只留下静态图。

界面截图要等夹具快照跑完后再补。现在仓库里还没有可用的 v0.4.6 截图。

## 安装

1. 打开 [Releases](https://github.com/noneedtobesad7-sketch/TiebaX/releases)，下载 IPA。
2. 用 LiveContainer 或 SideStore 导入并签名。未签名 IPA 不能直接安装。
3. 设备需要 iOS 18 或更新版本。

LiveContainer：先装好 LiveContainer，再导入 IPA，并从 LiveContainer 启动 TiebaX。

SideStore：把 IPA 传到 iPhone，在 SideStore 里安装，然后到 设置 → 通用 → VPN 与设备管理 信任对应证书。免费证书大约 7 天需要刷新一次。

当前已发布的预发布包见 [Releases](https://github.com/noneedtobesad7-sketch/TiebaX/releases)。v0.4.6 会在 IPA 核对后放到 Releases。

## 构建

本机需要 Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：

```bash
xcodegen generate
xcodebuild -project TiebaX.xcodeproj -scheme TiebaX -sdk iphoneos -configuration Release build CODE_SIGNING_ALLOWED=NO
```

GitHub Actions 使用 `xcode-27` runner。流程会先生成未签名 IPA 并上传产物，然后再跑单元测试和夹具截图。

## 致谢

协议与实现参考了这些项目，特此致谢：

- [toamdou/TiebaLite-IOS](https://github.com/toamdou/TiebaLite-IOS)（GPL-3.0）
- [infinityf4p/TiebaPure-iOS](https://github.com/infinityf4p/TiebaPure-iOS)（GPL-3.0）
- [HuanCheng65/TiebaLite](https://github.com/HuanCheng65/TiebaLite)（GPL-3.0）
- [lumina37/aiotieba](https://github.com/lumina37/aiotieba)
- [n0099/tbclient.protobuf](https://github.com/n0099/tbclient.protobuf)

## 许可证

本项目使用 [GPL-3.0](LICENSE)。

## 免责声明

TiebaX 是非官方客户端，与百度没有隶属关系，仅供个人学习。贴吧数据版权归百度所有。
