# 定时专注入口研究 · 2026-12-02

## 要回答的问题

用户点 Focus Time 旁边的日历，下一步想做什么？本轮做了公开评论研究和竞品流程核对。首次与回访的区分是供产品验证的假设。评论没有记录用户点击日历时的意图。

## 方法

取美国 App Store 的 Opal、AppBlock、ScreenZen 按最新排序的前三页，每款 150 条，合计 450 条独立评论。以 Apple 评论 ID 去重。样本更新日期从 2026-03-02 到 2026-11-30。筛出标题或正文英语词首包含 schedul 的 19 条，逐条阅读。这个筛法会漏掉只说 bedtime、work hours 等词的人。三个产品各取相同条数，覆盖的时间跨度不同。评论来自愿意留言的人，不能用于推算需求占比、市场排名或本产品转化率。

## 观察与设计判断

- AppBlock 的 14818162244、14717968961、13999759520 都明确看重跨多天的设置。14237272065 给出 8 PM 到次日 10 AM 的实际用法。首次进入应让人从一个符合生活习惯的时段出发，看到下次具体何时执行。没有足够证据把任一模板定为最受欢迎。
- Opal 的 14705377375、AppBlock 的 14336659094 和 13866572062 描述了实际屏蔽与预期时段不符。Opal 的 14743481323 与 AppBlock 的 14374422957 还提到手动计时与计划相互干扰。回访首屏应优先显示正在执行或下一张票，写明时间。重叠时，单张票只说明该计划的结束时间。
- ScreenZen 的 14798812569 提到不同计划挡不同 App。继承 Your limits 的选择可以少一步，保存前仍应显示具体范围，让用户有机会修改。
- 本项目已有一条直接反馈，三张模板票容易误认成已启用计划。建议空态标题用 Choose a template，进入编辑后由明确的启用动作完成创建。回访列表只摆已保存的票，新建走次级入口。
- Opal 的 14603895464 提到结束时推送解封会勾起打开社交 App 的念头。确认执行时间可以放在用户主动打开的页面里。

## 可复核的样本

用评论 ID 和标题定位。Apple 的最新评论分页会随新评论移动，下面的页码是取样当天的位置。

| 产品 | 更新日期 | 标题 | 评论 ID | 取样页 |
|---|---|---|---|---|
| Opal | 2026-11-02 | screentime blank, timer conflicts, and more | 14743481323 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1497465230/sortby=mostrecent/json) |
| Opal | 2026-10-24 | The new user interface broke the app | 14705377375 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1497465230/sortby=mostrecent/json) |
| Opal | 2026-10-20 | Helpful but Flawed | 14690167650 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1497465230/sortby=mostrecent/json) |
| Opal | 2026-09-28 | One big flaw | 14603895464 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1497465230/sortby=mostrecent/json) |
| AppBlock | 2026-11-21 | Premium Blocks Basic Usage | 14818162244 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-10-27 | Worth the money | 14717968961 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-10-16 | Life Changing | 14675471751 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-09-17 | the premium is worth it if you’re really struggling | 14561905032 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-09-13 | Very good | 14544221245 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-08-29 | Helpful, but too many glitches | 14485673884 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-08-01 | Quick block feature is useless. | 14374422957 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-07-22 | Doesn’t do anything! | 14336659094 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-06-28 | Some features don’t work as described | 14237272065 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-06-18 | This app is a life saver | 14197673720 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-06-05 | This Saved My Day Trading | 14146849755 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-04-26 | Greedy | 13999759520 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-03-19 | Something is broken | 13866572062 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1515753232/sortby=mostrecent/json) |
| AppBlock | 2026-03-04 | Too many bugs | 13814030446 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1515753232/sortby=mostrecent/json) |
| ScreenZen | 2026-11-16 | So good | 14798812569 | [Apple](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1541027222/sortby=mostrecent/json) |

## 竞品及社区对照

- [Opal 官方计划设置流程](https://help.opalapp.com/article/how-to-use-schedules)
- [AppBlock iOS 使用指引](https://appblock.app/help/apple/how-to-use/)
- [用户希望晚上九点到早上九点屏蔽](https://www.reddit.com/r/digitalminimalism/comments/1hh81up)
- [一位用户实际拆分的早晨、工作和晚间时段](https://www.reddit.com/r/ADHD/comments/1fsftn0)

## 本产品下一轮验证

找 6 位没用过此功能的人，无提示给出两项任务。先请对方设置每晚 11 点到次日 7 点屏蔽小红书，记录第一下点哪里、选模板后是否以为已启用、是否成功保存。再给出已保存计划的界面，请对方说出今晚哪条会启动、几点结束、影响哪个 App。两项分开计数。设计目标为每项至少 5/6 独立完成，只作明显可用性问题的初步筛查。另找已有计划的人，先问最近一次为什么回来，由对方自己描述确认、修改或其他动机。
## 临时专注与定时专注，入口该给谁

在同一批美区评论中回查两种用法。Opal 的 14810099245 想临时锁 20 分钟，14613420809 喜欢每天上午十点到晚上八点自动执行。AppBlock 的 14374422957 已经用计划，仍需要 Quick Block。ScreenZen 的 14798812569 已有多条计划，希望临时学习也能一键开启。后两例说明同一个人会有两种意图。评论和公开研究都没有提供可比的两种模式使用率。[Opal 临时使用](https://itunes.apple.com/us/rss/customerreviews/page=1/id=1497465230/sortby=mostrecent/json) · [Opal 定时使用](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1497465230/sortby=mostrecent/json) · [AppBlock](https://itunes.apple.com/us/rss/customerreviews/page=2/id=1515753232/sortby=mostrecent/json) · [ScreenZen](https://itunes.apple.com/us/rss/customerreviews/page=3/id=1541027222/sortby=mostrecent/json)

设计假设：打开秒表默认进入 Focus now，旁边有文字入口 Schedules。时长、屏蔽对象、开始依次呈现。验证需求时，让愿意参与的用户记录一周内每次主动打开秒表想做什么，同时记录是否已有自动计划。验证入口时，将“现在专注 25 分钟”和“每晚 11 点开始”两项任务交换顺序，观察第一下点哪里。自动开始次数、主动进入次数、使用过各模式的人数分别计算。
