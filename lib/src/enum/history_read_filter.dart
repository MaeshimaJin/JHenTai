enum HistoryReadFilter {
  all('historyFilterAll'),
  read('historyFilterRead'),
  unread('historyFilterUnread');

  final String label;
  const HistoryReadFilter(this.label);
}
