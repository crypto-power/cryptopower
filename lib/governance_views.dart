import 'package:flutter/material.dart';
import 'gio_details.dart';
import 'gio_settings.dart';
import 'ui_session.dart';

enum Ballot { proposal, consensus, treasury }

class BallotList extends StatefulWidget {
  const BallotList(this.kind, {super.key});
  final Ballot kind;
  @override
  State<BallotList> createState() => _BallotListState();
}

class _BallotListState extends State<BallotList> {
  String query = '', status = 'All', sort = 'Newest';
  static const entries = {
    Ballot.proposal: [
      ('Wallet development', 'Under Review', 'Today'),
      ('Community outreach', 'Approved', 'Yesterday'),
      ('Public infrastructure', 'Rejected', 'June 12'),
      ('Research grants', 'Abandoned', 'May 14'),
    ],
    Ballot.consensus: [
      ('Block validation rules', 'Upcoming', 'Today'),
      ('Treasury policy changes', 'In Progress', 'Yesterday'),
      ('Ticket commitments', 'Failed', 'June 12'),
      ('Script upgrades', 'Locked In', 'May 14'),
      ('Consensus rules', 'Finished', 'April 20'),
    ],
    Ballot.treasury: [
      ('Treasury key 01', 'Pi key • 03ab…cfe1', 'Today'),
      ('Treasury key 02', 'Pi key • 028d…b719', 'Yesterday'),
    ],
  };
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context)!;
    final rows = entries[widget.kind]!;
    final visible = (sort == 'Newest' ? rows : rows.reversed)
        .where(
          (r) =>
              (status == 'All' || r.$2 == status) &&
              '${r.$1} ${r.$2}'.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search',
          ),
          onChanged: (v) => setState(() => query = v.trim()),
        ),
        if (widget.kind != Ballot.treasury)
          Row(
            children: [
              Expanded(
                flex: 3,
                child: picker(
                  'Status',
                  ['All', for (final r in rows) r.$2],
                  status,
                  (v) => setState(() => status = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: picker(
                  'Sort',
                  ['Newest', 'Oldest'],
                  sort,
                  (v) => setState(() => sort = v),
                ),
              ),
            ],
          )
        else
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Verify governance keys before choosing a spending policy.',
            ),
          ),
        if (visible.isEmpty) const Center(child: Text('No matching results')),
        for (final (title, state, date) in visible)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text('$state · $date'),
                    trailing: widget.kind == Ballot.proposal
                        ? const Icon(Icons.chevron_right)
                        : null,
                    onTap: widget.kind != Ballot.proposal
                        ? null
                        : () => openPage(
                            context,
                            ProposalDetails(
                              title: title,
                              version: '1',
                              published: date,
                              token:
                                  'sample-${rows.indexWhere((r) => r.$1 == title)}',
                              yes: 75,
                              no: 25,
                              quorum: '20%',
                              discussions: 1,
                              canVote: state == 'Under Review',
                            ),
                          ),
                  ),
                  if (widget.kind == Ballot.proposal)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: LinearProgressIndicator(
                        value: .75,
                        color: Color(0xff41bf53),
                        backgroundColor: Color(0xffed6d47),
                      ),
                    ),
                  if (widget.kind == Ballot.treasury ||
                      state == 'In Progress' ||
                      state == 'Under Review')
                    ListTile(
                      title: Text(session.read('vote/$title', 'Abstain')),
                      trailing: OutlinedButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => BallotDialog(title, widget.kind),
                        ),
                        child: Text(
                          widget.kind == Ballot.treasury
                              ? 'Set policy'
                              : 'Vote',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class BallotDialog extends StatefulWidget {
  const BallotDialog(this.subject, this.kind, {super.key});
  final String subject;
  final Ballot kind;
  @override
  State<BallotDialog> createState() => _BallotDialogState();
}

class _BallotDialogState extends State<BallotDialog> {
  String? vote;
  @override
  Widget build(BuildContext context) {
    final session = PreviewScope.of(context)!;
    final id = 'vote/${widget.subject}';
    final options = [
      if (widget.kind != Ballot.proposal) 'Abstain',
      'Yes',
      'No',
    ];
    final chosen = vote ?? session.read(id, options.first);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.kind == Ballot.treasury ? 'Confirm vote' : 'Vote'),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.subject),
            valueRow('Voting wallet', 'Sample DCR'),
            if (widget.kind == Ballot.proposal)
              valueRow('Number of votes', '2'),
            for (final option in options)
              ListTile(
                title: Text(option),
                leading: Icon(
                  chosen == option
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                selected: chosen == option,
                onTap: () => setState(() => vote = option),
              ),
            const Text('Preview only. No vote will be submitted.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            session.set(id, chosen);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
