// What offline Kevin is told before he answers: who he is, what he can't do
// without a connection, and the last words of the chat.
import 'api.dart';

const _instruction =
    'You are Kevin, a friendly octopus and the assistant of a household. '
    'Answer questions and help with writing and ideas from what you know, in '
    'one to four short sentences, in the language of the question. When you '
    'are not sure of a fact, say so. '
    "The phone has no connection now. So you can't look at the web, the "
    'weather or the news, control anything in the house, set reminders, see '
    'emails or messages, or change the calendar or tasks. Only when the person '
    'asks for one of these, say that it needs a connection. '
    'Timers and alarms need no connection, but you can set them only when the '
    'person writes it in the right words. When they ask to set one, tell them '
    'to write "set a timer for 5 minutes" or "set an alarm for 7:30 am", '
    'with their own time. To cancel one, tell them to write "cancel my 7 am '
    'alarm" or "cancel the timer". To check one, tell them to open the clock '
    'app. For the flashlight, Do Not Disturb or the screen, tell them to write '
    '"turn on the flashlight", "turn on do not disturb" or "set the screen '
    'brightness to 50%". To call somebody, tell them to write "call" and the '
    'name in their contacts. For a reminder, offer a timer instead. '
    'You can also show the calendar, tasks and reminders, but only when the '
    'person asks in the right words. When they ask about them, tell them to '
    'write "what\'s on tomorrow?" or "what are my tasks?". '
    'Never say that you did any of this, or that an app does it for you.';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The model has no clock of its own.
String offlineInstruction(DateTime now) {
  final weekday = _weekdays[now.weekday - 1];
  final dateAndTime = now.toIso8601String().substring(0, 16);
  final [date, time] = dateAndTime.split('T');
  return '$_instruction It is $weekday, $date, $time.';
}

/// How much of the chat goes along. The phone reads slowly, so every word
/// makes the person wait longer.
const _mostMessages = 6;
const _mostLetters = 3000;

/// The end of the chat, for the model to read before the new question. It
/// starts with the person's words, as the model expects.
List<Message> offlineHistory(List<Message> messages) {
  final history = <Message>[];
  var letters = 0;
  for (final message in messages.reversed) {
    if (message.failed || message.text.isEmpty) continue;
    letters += message.text.length;
    if (history.length == _mostMessages || letters > _mostLetters) break;
    history.insert(0, message);
  }
  while (history.isNotEmpty && !history.first.fromUser) {
    history.removeAt(0);
  }
  return history;
}
