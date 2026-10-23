import 'package:intentions/intentions.dart';

/// Which end of a turn the inspector reads it from: the prompt with the
/// steps that answered it, or the steps with the reply they led to.
@model
enum TurnFace { prompt, response }
