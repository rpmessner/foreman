| state | event | result | effects |
| --- | --- | --- | --- |
| discovering | reconcile | stay | discover_pull() |
| discovering | ask | -> waiting |  |
| discovering | answer | invalid |  |
| discovering | dispatch | invalid |  |
| discovering | conflict | invalid |  |
| discovering | verified | -> verified |  |
| discovering | install | invalid |  |
| discovering | close | invalid |  |
| discovering | correct | invalid |  |
| discovering | run_command | invalid |  |
| discovering | command_passed | invalid |  |
| discovering | report_failure | invalid |  |
| discovering | ask_owner | invalid |  |
| discovering | report_settled | invalid |  |
| discovering | block_finish | invalid |  |
| discovering | stop | stay | drop_intent() |
| waiting | reconcile | ignored |  |
| waiting | ask | invalid |  |
| waiting | answer [sent_back?] | stay | return_to_build() |
| waiting | answer | -> checking |  |
| waiting | dispatch | invalid |  |
| waiting | conflict | invalid |  |
| waiting | verified | invalid |  |
| waiting | install | invalid |  |
| waiting | close | invalid |  |
| waiting | correct | invalid |  |
| waiting | run_command | invalid |  |
| waiting | command_passed | invalid |  |
| waiting | report_failure | invalid |  |
| waiting | ask_owner | invalid |  |
| waiting | report_settled | invalid |  |
| waiting | block_finish | invalid |  |
| waiting | stop | stay | drop_intent() |
| checking | reconcile | stay | check_answer() |
| checking | ask | -> waiting |  |
| checking | answer | invalid |  |
| checking | dispatch | -> dispatched |  |
| checking | conflict | invalid |  |
| checking | verified | -> verified |  |
| checking | install | invalid |  |
| checking | close | invalid |  |
| checking | correct | invalid |  |
| checking | run_command | invalid |  |
| checking | command_passed | invalid |  |
| checking | report_failure | invalid |  |
| checking | ask_owner | invalid |  |
| checking | report_settled | invalid |  |
| checking | block_finish | invalid |  |
| checking | stop [already_merged?] | stay |  |
| checking | stop | stay | drop_intent() |
| dispatched | reconcile | stay | verify_dispatch() |
| dispatched | ask | invalid |  |
| dispatched | answer | invalid |  |
| dispatched | dispatch | invalid |  |
| dispatched | conflict | stay | return_to_build() |
| dispatched | verified | -> verified |  |
| dispatched | install | invalid |  |
| dispatched | close | invalid |  |
| dispatched | correct | invalid |  |
| dispatched | run_command | invalid |  |
| dispatched | command_passed | invalid |  |
| dispatched | report_failure | invalid |  |
| dispatched | ask_owner | invalid |  |
| dispatched | report_settled | invalid |  |
| dispatched | block_finish | invalid |  |
| dispatched | stop | ignored |  |
| verified | reconcile | stay | prepare_closeout() |
| verified | ask | invalid |  |
| verified | answer | invalid |  |
| verified | dispatch | invalid |  |
| verified | conflict | invalid |  |
| verified | verified | invalid |  |
| verified | install | -> installing |  |
| verified | close | -> closing |  |
| verified | correct | invalid |  |
| verified | run_command | invalid |  |
| verified | command_passed | invalid |  |
| verified | report_failure | invalid |  |
| verified | ask_owner | invalid |  |
| verified | report_settled | invalid |  |
| verified | block_finish | invalid |  |
| verified | stop | ignored |  |
| installing | reconcile | stay | interrupted_install() |
| installing | ask | invalid |  |
| installing | answer | invalid |  |
| installing | dispatch | invalid |  |
| installing | conflict | invalid |  |
| installing | verified | invalid |  |
| installing | install | invalid |  |
| installing | close | -> closing |  |
| installing | correct | invalid |  |
| installing | run_command | invalid |  |
| installing | command_passed | invalid |  |
| installing | report_failure | invalid |  |
| installing | ask_owner | invalid |  |
| installing | report_settled | invalid |  |
| installing | block_finish | invalid |  |
| installing | stop | ignored |  |
| closing | reconcile | stay | finish_closeout() |
| closing | ask | invalid |  |
| closing | answer | invalid |  |
| closing | dispatch | invalid |  |
| closing | conflict | invalid |  |
| closing | verified | invalid |  |
| closing | install | invalid |  |
| closing | close | invalid |  |
| closing | correct | -> correcting |  |
| closing | run_command | invalid |  |
| closing | command_passed | invalid |  |
| closing | report_failure | -> reporting |  |
| closing | ask_owner | invalid |  |
| closing | report_settled | invalid |  |
| closing | block_finish | -> blocked |  |
| closing | stop | ignored |  |
| correcting | reconcile | stay | correct_closeout() |
| correcting | ask | invalid |  |
| correcting | answer | invalid |  |
| correcting | dispatch | invalid |  |
| correcting | conflict | invalid |  |
| correcting | verified | invalid |  |
| correcting | install | invalid |  |
| correcting | close | -> closing |  |
| correcting | correct | invalid |  |
| correcting | run_command | -> running_correction |  |
| correcting | command_passed | invalid |  |
| correcting | report_failure | invalid |  |
| correcting | ask_owner | invalid |  |
| correcting | report_settled | invalid |  |
| correcting | block_finish | invalid |  |
| correcting | stop | ignored |  |
| running_correction | reconcile | stay | interrupted_correction() |
| running_correction | ask | invalid |  |
| running_correction | answer | invalid |  |
| running_correction | dispatch | invalid |  |
| running_correction | conflict | invalid |  |
| running_correction | verified | invalid |  |
| running_correction | install | invalid |  |
| running_correction | close | invalid |  |
| running_correction | correct | invalid |  |
| running_correction | run_command | invalid |  |
| running_correction | command_passed | -> correcting |  |
| running_correction | report_failure | -> reporting |  |
| running_correction | ask_owner | invalid |  |
| running_correction | report_settled | invalid |  |
| running_correction | block_finish | invalid |  |
| running_correction | stop | ignored |  |
| reporting | reconcile | stay | report_closeout() |
| reporting | ask | invalid |  |
| reporting | answer | invalid |  |
| reporting | dispatch | invalid |  |
| reporting | conflict | invalid |  |
| reporting | verified | invalid |  |
| reporting | install | invalid |  |
| reporting | close | invalid |  |
| reporting | correct | invalid |  |
| reporting | run_command | invalid |  |
| reporting | command_passed | invalid |  |
| reporting | report_failure | invalid |  |
| reporting | ask_owner | -> report_waiting |  |
| reporting | report_settled | -> closing |  |
| reporting | block_finish | invalid |  |
| reporting | stop | ignored |  |
| report_waiting | reconcile | ignored |  |
| report_waiting | ask | invalid |  |
| report_waiting | answer | invalid |  |
| report_waiting | dispatch | invalid |  |
| report_waiting | conflict | invalid |  |
| report_waiting | verified | invalid |  |
| report_waiting | install | invalid |  |
| report_waiting | close | invalid |  |
| report_waiting | correct | invalid |  |
| report_waiting | run_command | invalid |  |
| report_waiting | command_passed | invalid |  |
| report_waiting | report_failure | invalid |  |
| report_waiting | ask_owner | invalid |  |
| report_waiting | report_settled | -> closing |  |
| report_waiting | block_finish | invalid |  |
| report_waiting | stop | -> closing | cancel_report() |
| blocked | reconcile | stay | blocked_closeout() |
| blocked | ask | invalid |  |
| blocked | answer | invalid |  |
| blocked | dispatch | invalid |  |
| blocked | conflict | invalid |  |
| blocked | verified | invalid |  |
| blocked | install | invalid |  |
| blocked | close | invalid |  |
| blocked | correct | invalid |  |
| blocked | run_command | invalid |  |
| blocked | command_passed | invalid |  |
| blocked | report_failure | invalid |  |
| blocked | ask_owner | invalid |  |
| blocked | report_settled | invalid |  |
| blocked | block_finish | invalid |  |
| blocked | stop | ignored |  |
