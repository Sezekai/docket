import 'dates.dart';
import 'model.dart';
import 'quickadd.dart';
import 'store.dart';

/// Example tasks for the self-test (and screenshots).
void addSamples(Store s, {DateTime? now}) {
  final n = now ?? DateTime.now();
  s.batch(() {
    final home = s.create(T.project, {'name': 'Home', 'color': '#4073ff', 'order': 1.0, 'favorite': true});
    final work = s.create(T.project, {'name': 'Work', 'color': '#ff9933', 'order': 2.0, 'view': 'board'});
    s.create(T.project, {'name': 'Meetings', 'color': '#af38eb', 'order': 3.0, 'parent': work});
    s.create(T.project, {'name': 'Trip to Japan', 'color': '#e05194', 'order': 4.0});
    s.create(T.section, {'name': 'Bills', 'project': home, 'order': 1.0});
    s.create(T.section, {'name': 'Garden', 'project': home, 'order': 2.0});
    s.create(T.section, {'name': 'To do', 'project': work, 'order': 1.0});
    final lists = s.create(T.project, {'name': 'Errands and Other Long Lists', 'color': '#14aaf5', 'order': 5.0});
    s.create(T.section, {'name': 'PC Stuff', 'project': lists, 'order': 1.0});
    s.create(T.section, {'name': 'Doing', 'project': work, 'order': 2.0});
    s.create(T.section, {'name': 'Done', 'project': work, 'order': 3.0});
    s.create(T.label, {'name': 'errands', 'color': '#299438', 'order': 1.0});
    s.create(T.label, {'name': 'waiting', 'color': '#fad000', 'order': 2.0, 'favorite': true});
    s.create(T.filter, {'name': 'Urgent', 'query': '(today | overdue) & (p1 | p2)', 'color': '#db4035', 'order': 1.0, 'favorite': true});
    s.create(T.filter, {'name': 'Waiting on others', 'query': '@waiting', 'color': '#fad000', 'order': 2.0});
    const lines = [
      'Pay rent every 1st #Home /Bills p1',
      'Water the plants every 3 days #Home /Garden',
      'Renew car insurance {jan 20} #Home /Bills p2 @waiting',
      'Buy milk and bread today @errands p2',
      'Call the dentist tomorrow 10am',
      'Send the weekly report every fri at 4pm #Work /To do p2',
      'Review pull requests today 2pm for 45m #Work /Doing',
      'Plan the offsite next week #Work /To do',
      'Team stand-up every weekday at 9:30 #Meetings for 15m',
      'Book flights #Trip to Japan p1 jan 10',
      'Pack the rail pass #Trip to Japan',
      'Read **Atomic Habits** chapter 3 every day at 9pm',
      'Take the bins out every tue',
      'Clear the gutters yesterday #Home /Garden',
      'Make a backup of the PC to the external drive using the guide every 3 months starting 24 apr 2024 #Errands and Other Long Lists /PC Stuff @errands',
      'Check whether the parcel tracking has reached the depot and chase it up if not 14 oct 2024 #Errands and Other Long Lists /PC Stuff p3',
      'Tell the garage about the noise from the front left wheel yesterday #Errands and Other Long Lists p2 @waiting',
    ];
    for (final l in lines) {
      saveQuickAdd(parseQuickAdd(l, s, now: n), s);
    }
    final flights = s.tasks.firstWhere((t) => t.title == 'Book flights');
    s.addTask(title: 'Compare prices', parent: flights.id);
    final seats = s.addTask(title: 'Choose seats', parent: flights.id);
    s.addTask(title: 'Window or aisle?', parent: seats);
    s.create(T.comment, {'task': flights.id, 'text': 'Look at [Skyscanner](https://www.skyscanner.net) first.', 'posted': n.millisecondsSinceEpoch});
    // A repeating task with past completions, and a finished one.
    final plants = s.tasks.firstWhere((t) => t.title == 'Water the plants');
    s.complete(plants, at: n.subtract(const Duration(days: 6)));
    s.complete(s.task(plants.id)!, at: n.subtract(const Duration(days: 3)));
    final milk = s.addTask(title: 'Post the parcel', due: Due(date: Day.of(n)));
    s.complete(s.task(milk)!, at: n.subtract(const Duration(hours: 2)));
    final today = Day.of(n);
    s.create(T.contract, {
      'name': 'Phone contract', 'kind': 'contract', 'provider': 'Three', 'amount': 18.0, 'currency': 'GBP', 'freq': 'month',
      'next': today.add(9).toString(), 'end': today.add(80).toString(), 'notice': 30, 'autoRenew': true, 'account': 'Debit card',
      'category': 'Phone', 'remind': [7, 1],
    });
    s.create(T.contract, {
      'name': 'Netflix', 'kind': 'payment', 'provider': 'Netflix', 'amount': 10.99, 'currency': 'GBP', 'freq': 'month',
      'next': today.add(3).toString(), 'category': 'Subscriptions', 'remind': [1],
    });
    s.create(T.contract, {
      'name': 'Passport', 'kind': 'expiry', 'provider': 'HM Passport Office', 'end': today.add(200).toString(), 'category': 'ID', 'remind': [90, 30],
    });
    s.create(T.contract, {
      'name': 'Home insurance', 'kind': 'payment', 'provider': 'Aviva', 'amount': 240.0, 'currency': 'GBP', 'freq': 'year',
      'next': today.add(40).toString(), 'notice': 14, 'autoRenew': true, 'category': 'Insurance', 'remind': [30, 7],
    });
  }, undoable: false);
}
