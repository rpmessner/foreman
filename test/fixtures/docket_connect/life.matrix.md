| state | event | result | effects |
| --- | --- | --- | --- |
| unseen | start [declined?] | -> finished | decline() |
| unseen | start | -> offered | accept() |
| unseen | progress | invalid |  |
| unseen | ask | invalid |  |
| unseen | answer | invalid |  |
| unseen | stop | invalid |  |
| unseen | finish | invalid |  |
| unseen | recover_workspace | invalid |  |
| offered | start | invalid |  |
| offered | progress [allowed_stage?] | -> working | record_stage() |
| offered | progress | stay | name_allowed_stages() |
| offered | ask | invalid |  |
| offered | answer | invalid |  |
| offered | stop | -> stopping | stop_run() |
| offered | finish [agent_only_done?] | stay | foreman_only_finish() |
| offered | finish [can_decline_offer?] | -> finished | record_finish() |
| offered | finish | invalid |  |
| offered | recover_workspace | stay | interrupt_start() |
| working | start | invalid |  |
| working | progress [check_progress?] | stay | report_checks() |
| working | progress [allowed_stage?] | -> working | record_stage() |
| working | progress | stay | name_allowed_stages() |
| working | ask [allowed_ask?] | -> waiting | open_ask() |
| working | ask | stay | blocked_ask() |
| working | answer | invalid |  |
| working | stop | -> stopping | stop_run() |
| working | finish [agent_stops?] | -> finished | record_finish() |
| working | finish [child_at_exit?] | stay | return_child() |
| working | finish [agent_only_done?] | stay | foreman_only_finish() |
| working | finish [agent_child?] | stay | blocked_child_exit() |
| working | finish [unapproved_merge?] | stay | blocked_merge() |
| working | finish [can_finish?] | -> finished | record_finish() |
| working | finish | stay | blocked_finish() |
| working | recover_workspace | ignored |  |
| waiting | start | invalid |  |
| waiting | progress | invalid |  |
| waiting | ask | invalid |  |
| waiting | answer [matching_answer?] | -> working | deliver_answer() |
| waiting | answer | stay | stale_answer() |
| waiting | stop | -> stopping | stop_run() |
| waiting | finish [agent_only_done?] | stay | foreman_only_finish() |
| waiting | finish [agent_child?] | stay | blocked_child_exit() |
| waiting | finish [unapproved_merge?] | stay | blocked_merge() |
| waiting | finish [can_finish?] | -> finished | record_finish() |
| waiting | finish | stay | blocked_finish() |
| waiting | recover_workspace | ignored |  |
| stopping | start | invalid |  |
| stopping | progress | invalid |  |
| stopping | ask | invalid |  |
| stopping | answer | invalid |  |
| stopping | stop | invalid |  |
| stopping | finish [agent_only_done?] | stay | foreman_only_finish() |
| stopping | finish [agent_child?] | stay | blocked_child_exit() |
| stopping | finish [unapproved_merge?] | stay | blocked_merge() |
| stopping | finish [can_finish?] | -> finished | record_finish() |
| stopping | finish | stay | blocked_finish() |
| stopping | recover_workspace | stay | end_workspace() |
| finished | start | invalid |  |
| finished | progress | invalid |  |
| finished | ask | invalid |  |
| finished | answer | invalid |  |
| finished | stop | invalid |  |
| finished | finish | invalid |  |
| finished | recover_workspace | stay | end_workspace() |
