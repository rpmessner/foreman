| state | event | result | effects |
| --- | --- | --- | --- |
| discovering | reconcile | stay | discover_pull() |
| discovering | ask | -> waiting |  |
| discovering | answer | invalid |  |
| discovering | dispatch | invalid |  |
| discovering | verified | -> verified |  |
| discovering | install | invalid |  |
| discovering | close | invalid |  |
| discovering | stop | stay | drop_intent() |
| waiting | reconcile | ignored |  |
| waiting | ask | invalid |  |
| waiting | answer [sent_back?] | stay | return_to_build() |
| waiting | answer | -> checking |  |
| waiting | dispatch | invalid |  |
| waiting | verified | invalid |  |
| waiting | install | invalid |  |
| waiting | close | invalid |  |
| waiting | stop | stay | drop_intent() |
| checking | reconcile | stay | check_answer() |
| checking | ask | -> waiting |  |
| checking | answer | invalid |  |
| checking | dispatch | -> dispatched |  |
| checking | verified | -> verified |  |
| checking | install | invalid |  |
| checking | close | invalid |  |
| checking | stop [already_merged?] | stay |  |
| checking | stop | stay | drop_intent() |
| dispatched | reconcile | stay | verify_dispatch() |
| dispatched | ask | invalid |  |
| dispatched | answer | invalid |  |
| dispatched | dispatch | invalid |  |
| dispatched | verified | -> verified |  |
| dispatched | install | invalid |  |
| dispatched | close | invalid |  |
| dispatched | stop | ignored |  |
| verified | reconcile | stay | prepare_closeout() |
| verified | ask | invalid |  |
| verified | answer | invalid |  |
| verified | dispatch | invalid |  |
| verified | verified | invalid |  |
| verified | install | -> installing |  |
| verified | close | -> closing |  |
| verified | stop | ignored |  |
| installing | reconcile | stay | interrupted_install() |
| installing | ask | invalid |  |
| installing | answer | invalid |  |
| installing | dispatch | invalid |  |
| installing | verified | invalid |  |
| installing | install | invalid |  |
| installing | close | -> closing |  |
| installing | stop | ignored |  |
| closing | reconcile | stay | finish_closeout() |
| closing | ask | invalid |  |
| closing | answer | invalid |  |
| closing | dispatch | invalid |  |
| closing | verified | invalid |  |
| closing | install | invalid |  |
| closing | close | invalid |  |
| closing | stop | ignored |  |
