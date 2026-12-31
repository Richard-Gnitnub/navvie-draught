# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise delivery reporting with an offline owner merge and fictional tickets."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

if not __debug__:
    raise SystemExit('Delivery tests require Python assertions')

tool = Path(__file__).resolve().with_name('assess-delivery')
env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM='1', GIT_ALLOW_PROTOCOL='')

with tempfile.TemporaryDirectory() as tmp:
    repo = Path(tmp)

    def git(*args):
        return subprocess.check_output(['git', '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
                                        *args], cwd=repo, env=env, text=True).strip()

    git('init', '-q', '-b', 'main')
    for path in ['AGENTS.md', 'edited', 'removed', 'mode']:
        (repo / path).write_text('original')
    git('add', '.')
    git('commit', '-qm', 'base')
    base = git('rev-parse', 'HEAD')
    git('switch', '-qc', 'topic')
    (repo / 'save.pas').write_text('unit save;')
    (repo / 'edited').write_text('changed')
    (repo / 'removed').unlink()
    (repo / 'mode').chmod(0o755)
    git('add', '-A')
    git('commit', '-qm', 'save a drawing')
    tested = git('rev-parse', 'HEAD')
    git('switch', '-q', 'main')
    git('merge', '-q', '--no-ff', '-m', 'owner merge', 'topic')
    merged = git('rev-parse', 'HEAD')
    tree = git('rev-parse', 'HEAD^{tree}')
    git('update-ref', 'refs/remotes/origin/main', merged)

    criteria = {'18': {'Save': ['A save.pas'], 'Reopen': ['A open.pas']}}
    checks = {'Save': dict(result='PASS', tested=tested, evidence='save test', scope='content'),
              'Reopen': dict(result='PASS', tested=merged, evidence='reopen test')}
    evidence = dict(merge=merged, tickets={'18': checks})
    ticket = dict(number=18, state='OPEN', stateReason=None, blocking=dict(totalCount=0, nodes=[]))
    tracker = {'18': ticket}

    def assess(*options, status=1, merge=merged, raw=None, before=()):
        for name, record in [('criteria', criteria), ('evidence', evidence), ('tracker', tracker)]:
            (repo / name).write_text(json.dumps(record))
        if raw is not None:
            (repo / 'criteria').write_text(raw)
        process = subprocess.run([tool, *before, '--main', merged, '--merge', merge, '--criteria', 'criteria',
                                  '--evidence', 'evidence', '--tracker', 'tracker', *options],
                                 cwd=repo, env=env, capture_output=True, text=True)
        assert process.returncode == status, process
        if status == 2:
            assert not process.stdout and process.stderr.startswith('Assessment unavailable:'), process
            return
        assert not process.stderr, process
        return json.loads(process.stdout)

    # A passing test cannot establish delivery of an absent change.
    report = assess()
    item = report['tickets']['18']
    assert item['delivery'] == 'partial' and item['criteria']['Reopen']['missing'] == ['A open.pas']

    # This ticket instead requires two behaviours from the same change.
    criteria['18'] = {'Save': ['A save.pas'], 'Reopen': ['A save.pas']}
    checks['Reopen']['limitation'] = 'Older files excluded by agreement'
    report = assess(status=0)
    changes = ['A save.pas', 'D removed', 'M edited', 'M mode']
    assert (report['merge'], report['tree'], report['changes']) == (merged, tree, changes)
    item = report['tickets']['18']
    assert item['delivery'] == 'verified' and item['state'] == 'OPEN'
    assert item['attention'] == 'delivered but open'
    assert item['criteria']['Save']['tested'] == tested
    assert item['criteria']['Reopen']['tested'] == merged
    assert item['criteria']['Reopen']['limitation'] == 'Older files excluded by agreement'
    assert item['criteria']['Save']['evidence'] == 'save test'
    assert item['criteria']['Save']['changes'] == ['A save.pas']
    assert git('rev-parse', 'HEAD') == merged and json.loads((repo / 'tracker').read_text()) == tracker

    # Check both the review command and the assessment against hidden changes.
    env['GIT_EXTERNAL_DIFF'] = 'true'
    assert not git('diff', '--no-renames', merged + '^1', merged, '--')
    git('replace', merged, base)
    assert git('rev-parse', 'HEAD^{tree}') != tree
    diff = git('--no-replace-objects', 'diff', '--no-ext-diff', '--no-textconv', '--no-renames',
               merged + '^1', merged, '--')
    assert '+unit save;' in diff and assess(status=0)['changes'] == changes
    git('replace', '-d', merged)
    del env['GIT_EXTERNAL_DIFF']

    # The criteria list is independent of the supplied evidence.
    ticket.update(state='CLOSED', stateReason='COMPLETED')
    reopen = checks.pop('Reopen')
    for missing in [None, {}, dict(reopen, evidence=' '), dict(reopen, evidence='\u200b'),
                    dict(reopen, evidence='\x00'), dict(reopen, evidence='\ufe0f'),
                    dict(reopen, evidence='\u3164'), dict(reopen, tested=''),
                    dict(reopen, result='NOT RUN'), dict(reopen, result='BLOCKED')]:
        if missing is not None:
            checks['Reopen'] = missing
        item = assess()['tickets']['18']
        assert item['delivery'] == 'missing evidence'
        assert item['attention'] == 'inconsistent closure'
        assert item['criteria']['Reopen']['delivery'] == 'missing evidence'
        assert item['criteria']['Save']['delivery'] == 'verified'
    checks['Reopen'] = reopen

    for blank in (' ', '\u200b', '\x00', '\ufe0f', '\u3164', '\u2800'):
        criteria['18'][blank] = ['A save.pas']
        checks[blank] = reopen
        assess(status=2)
        del criteria['18'][blank], checks[blank]

    # Neither a stale PASS nor another criterion's evidence cancels contrary findings.
    for update, expected in [({'result': 'FAIL'}, 'partial'), ({'result': 'DISPUTED'}, 'disputed'),
                             ({'tested': base, 'scope': 'content'}, 'missing evidence'),
                             ({'tested': base}, 'missing evidence'), ({'tested': 'f' * 40}, 'missing evidence')]:
        checks['Reopen'] = {**reopen, **update}
        item = assess()['tickets']['18']
        assert item['delivery'] == expected and item['attention'] == 'inconsistent closure'
        assert item['criteria']['Reopen']['delivery'] == expected
    checks['Reopen'] = reopen
    evidence['merge'] = tested  # Same tree, different reviewed diff.
    assert assess()['tickets']['18']['delivery'] == 'disputed'
    evidence['merge'] = merged

    # Side parents, symbolic revisions and stale default-branch observations are not merge proof.
    assess(merge=tested, status=2)
    assess(merge='HEAD', status=2)
    git('update-ref', 'refs/remotes/origin/main', base)
    assess(status=2)
    git('update-ref', 'refs/remotes/origin/main', merged)

    # Adding a file does not satisfy a requirement to remove it.
    criteria['18']['Reopen'] = ['D save.pas']
    item = assess()['tickets']['18']
    assert item['criteria']['Reopen']['missing'] == ['D save.pas']
    assert item['delivery'] == 'partial'
    criteria['18']['Reopen'] = ['A save.pas']

    # Explicit expectations concern one ticket. The command never closes either ticket.
    criteria['22'] = {'Save': ['A save.pas']}
    evidence['tickets']['22'] = {'Save': checks['Save']}
    tracker['22'] = dict(ticket, number=22, state='OPEN', stateReason=None)
    items = assess('--expect-closed', '18', status=0)['tickets']
    assert items['18']['closure'] == 'confirmed' and items['18']['attention'] is None
    assert items['22']['closure'] is None and items['22']['attention'] == 'delivered but open'
    assert assess('--expect-closed', '22')['tickets']['22']['closure'] == 'unconfirmed'
    for reason in ('NOT_PLANNED', 'DUPLICATE'):
        ticket['stateReason'] = reason
        # Inconsistent closure alone must fail even without an explicit closure request.
        item = assess()['tickets']['18']
        assert item['delivery'] == 'verified' and item['closure'] is None
        item = assess('--expect-closed', '18')['tickets']['18']
        assert item['attention'] == 'inconsistent closure' and item['closure'] == 'unconfirmed'
    ticket['stateReason'] = 'COMPLETED'
    assess('--expect-closed', '99', status=2)

    # A second input must never silently replace conflicting identity or evidence.
    for flag, value in [('--main', base), ('--merge', tested), ('--criteria', 'other'),
                        ('--evidence', 'other'), ('--tracker', 'other')]:
        assess(before=(flag, value), status=2)
    items = assess('--expect-closed', '18', '--expect-closed', '22')['tickets']
    assert items['18']['closure'] == 'confirmed' and items['22']['closure'] == 'unconfirmed'

    # Seven direct dependents. Closing #18 clears only the first six.
    first = dict(number=18, state='OPEN', stateReason=None)
    other = dict(number=19, state='OPEN', stateReason=None)
    nodes = [dict(number=n, blockedBy=dict(totalCount=1, nodes=[first])) for n in (20, 21, 23, 24, 25, 26)]
    nodes.append(dict(number=28, blockedBy=dict(totalCount=2, nodes=[first, other])))
    ticket.update(state='OPEN', stateReason=None, blocking=dict(totalCount=7, nodes=nodes))
    before = assess(status=0)['tickets']['18']['remaining']
    assert before['28'] == [18, 19] and before['20'] == [18]
    ticket.update(state='CLOSED', stateReason='COMPLETED')
    first.update(state='CLOSED', stateReason='COMPLETED')
    after = assess('--expect-closed', '18', status=0)['tickets']['18']
    assert after['remaining'] == {'20': [], '21': [], '23': [], '24': [], '25': [], '26': [], '28': [19]}
    checks['Reopen'] = dict(reopen, result='DISPUTED')
    assert assess()['tickets']['18']['remaining']['28'] == [18, 19]
    checks['Reopen'] = reopen

    # Incomplete or inconsistent graph reads must never clear a prerequisite.
    for connection in [ticket['blocking'], nodes[-1]['blockedBy']]:
        last = connection['nodes'].pop()
        assess(status=2)
        connection['nodes'].append(connection['nodes'][0])
        assess(status=2)
        connection['nodes'][-1] = last
    nodes[-1]['blockedBy'] = dict(totalCount=1, nodes=[other])
    assess(status=2)
    nodes[-1]['blockedBy'] = dict(totalCount=2, nodes=[first, other])
    first.update(state='OPEN', stateReason=None)
    assess('--expect-closed', '18', status=2)
    first.update(state='CLOSED', stateReason='COMPLETED')

    # A second prerequisite list outside the agreed projection could conceal open #19.
    nodes[0]['number'] = 22
    assert assess(status=0)['tickets']['18']['remaining']['22'] == []
    for record, field in [(tracker['22'], 'blockedBy'), (ticket['blocking'], 'blockedBy'),
                          (nodes[0], 'blocking'), (nodes[0]['blockedBy'], 'blocking'), (first, 'blockedBy')]:
        record[field] = dict(totalCount=2, nodes=[first.copy(), other])
        assess(status=2)
        del record[field]
    nodes[0]['number'] = 20

    # Refuse ambiguous scope, malformed evidence and damaged tracker records.
    assess(raw='{}', status=2)
    text = json.dumps(criteria)
    assess(raw='{"18": {}, ' + text[1:], status=2)
    for record, field, value in [
        (criteria, '18', {}), (criteria['18'], 'Save', []), (criteria['18'], 'Save', 'A save.pas'),
        (ticket, 'state', 'UNKNOWN'), (first, 'stateReason', None), (ticket, 'blocking', None),
        (checks['Save'], 'result', 'MAYBE'), (checks['Save'], 'evidence', True),
        (checks, 'Save', []), (evidence, 'tickets', None),
    ]:
        saved = record[field]
        record[field] = value
        assess(status=2)
        record[field] = saved
    checks['Extra'] = dict(result='DISPUTED')
    assess(status=2)
    del checks['Extra']

    # Matching source trees do not transfer a revision-specific test or live observation.
    checks['Reopen'] = dict(reopen, tested=tested)
    items = assess()['tickets']
    assert items['18']['criteria']['Reopen']['delivery'] == 'missing evidence'
    assert items['22']['delivery'] == 'verified'
    checks['Reopen'] = reopen

    # Both intended tickets must list the shared dependent with the same prerequisites.
    blocker = dict(number=22, state='OPEN', stateReason=None)
    nodes[-1]['blockedBy'] = dict(totalCount=3, nodes=[first, other, blocker])
    assess(status=2)
    conflict = dict(number=28, blockedBy=dict(totalCount=2, nodes=[first, blocker]))
    tracker['22']['blocking'] = dict(totalCount=1, nodes=[conflict])
    assess(status=2)
    tracker['22']['blocking'] = dict(totalCount=1, nodes=[nodes[-1]])
    shared = assess(status=0)['tickets']
    assert shared['18']['remaining']['28'] == shared['22']['remaining']['28'] == [19, 22]
    nodes[-1]['blockedBy'] = dict(totalCount=2, nodes=[first, other])

    # An intended ticket can also be a direct dependent. Check both reads before confirming closure.
    dependent = dict(number=18, blockedBy=dict(totalCount=1, nodes=[blocker]))
    tracker['22']['blocking'] = dict(totalCount=1, nodes=[dependent])
    for fields in [dict(state='OPEN', stateReason=None), dict(state='CLOSED'), dict(stateReason='COMPLETED')]:
        dependent.update(fields)
        assess('--expect-closed', '18', status=2)
        dependent.pop('state', None)
        dependent.pop('stateReason', None)
    dependent.update(state='CLOSED', stateReason='COMPLETED')
    assert assess('--expect-closed', '18', status=0)['tickets']['18']['closure'] == 'confirmed'

    # A tracker record for a different issue cannot confirm a closure.
    ticket['number'] = 22
    assess('--expect-closed', '18', status=2)
    ticket['number'] = 18
    assert assess('--expect-closed', '18', status=0)['tickets']['18']['closure'] == 'confirmed'

    # A preservation criterion requires the same entry and mode on both sides of the merge.
    criteria['18']['Preserve'] = ['= AGENTS.md']
    checks['Preserve'] = dict(result='PASS', tested=merged, evidence='reviewed instructions')
    report = assess(status=0)
    assert report['tickets']['18']['criteria']['Preserve']['preserved'] == ['AGENTS.md']
    assert report['changes'] == changes
    for path in ['absent', 'save.pas', 'edited', 'removed', 'mode', '*.md']:
        criteria['18']['Preserve'] = [f'= {path}']
        item = assess()['tickets']['18']
        assert item['delivery'] == 'partial' and item['criteria']['Preserve']['missing'] == [f'= {path}']

print('PASS owner merge, delivery evidence, closure readback and remaining prerequisites')
