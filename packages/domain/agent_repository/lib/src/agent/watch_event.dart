import 'package:intentions/intentions.dart';

@model
enum WatchEvent {
  turn('turn_completed'),
  tool('tool_completed'),
  job('job_completed'),
  agent('agent_completed'),
  approval('approval_requested');

  const WatchEvent(this.key);
  final String key;
}
