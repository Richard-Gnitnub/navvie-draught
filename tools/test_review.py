# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the read-only review command with synthetic, local responses."""
import json
from pathlib import Path
import subprocess

if not __debug__:
    raise SystemExit('Review checks require Python assertions')

HEAD = 'a' * 40
REVIEW = Path(__file__).with_name('assess-review')


def assess(snapshot, status, head=HEAD):
    result = subprocess.run([REVIEW, '--head', head], input=json.dumps(snapshot),
                            capture_output=True, text=True)
    assert result.returncode == status, (result.stdout, result.stderr)
    report = json.loads(result.stdout)
    assert report['ready'] is (status == 0) and report['mergePermission'] is False
    return report


review = dict(headRefOid=HEAD, state='OPEN', isDraft=False, reviewDecision='CHANGES_REQUESTED',
              mergeable='MERGEABLE', mergeStateStatus='CLEAN',
              protection=dict(verified=True, required=['Public']),
              required=[dict(name='Public', state='SUCCESS', headRefOid=HEAD)],
              codeRabbit=dict(check='SUCCESS', notice='APPROVED', commit_id=HEAD, blockingComments=[]),
              threads=[], totalThreads=0)
blocked = assess(review, 1)
assert blocked['reviewDecision'] == 'CHANGES_REQUESTED' and 'CHANGES_REQUESTED' in blocked['blockers']
assert blocked['headRefOid'] == HEAD and blocked['codeRabbit']['check'] == 'SUCCESS'
assert blocked['required'][0]['state'] == 'SUCCESS' and blocked['mergeable'] == 'MERGEABLE'
assert blocked['protection']['verified'] and blocked['unresolved'] == []

# The notice names just one of the two unresolved discussions.
notice = dict(review['codeRabbit'], notice='WITHHELD', blockingComments=[23])
threads = [dict(comment_id=21, resolved=True, deferral=None), dict(comment_id=22, resolved=False, deferral=None),
           dict(comment_id=23, resolved=False, deferral=None)]
held = dict(review, codeRabbit=notice, threads=threads, totalThreads=3, mergeStateStatus='BLOCKED')
blocked = assess(held, 1)
assert blocked['unresolved'] == [22, 23] and blocked['blockingDiscussions'] == [23]
assert blocked['codeRabbit']['notice'] == 'WITHHELD' and 'CHANGES_REQUESTED' in blocked['blockers']

# Accepted risk and authority for one comment never clear the discussion.
deferral = dict(limitation='Some readers clip large sheets.',
                followUp='https://github.com/Richard-Gnitnub/navvie-draught/issues/123',
                ownerAcceptedRisk=True, authorisedComment=23)


def deferred(record):
    return dict(held, threads=[*threads[:2], dict(threads[2], deferral=record)])


report = assess(deferred(deferral), 1)
assert report['deferrals'] == {'23': 'complete'} and 23 in report['unresolved']

for field, bad in [('limitation', ' '), ('limitation', '\u3164'), ('limitation', '½'),
                   ('followUp', 'agreed later'),
                   ('followUp', deferral['followUp'] + '/fake'), ('ownerAcceptedRisk', 'true'),
                   ('ownerAcceptedRisk', False), ('authorisedComment', 22), ('authorisedComment', '*')]:
    incomplete = deferral.copy()
    del incomplete[field]
    for damage in (incomplete, dict(deferral, **{field: bad})):
        report = assess(deferred(damage), 1)
        assert report['deferrals'] == {'23': 'incomplete'}
        assert 'incomplete deferral 23' in report['blockers']

# Refresh every source after a push, including approval and required check identities.
approved = dict(review, reviewDecision='APPROVED')
assert assess(approved, 0)['blockers'] == []
new_head = 'b' * 40
stale = assess(approved, 1, new_head)
assert stale['headRefOid'] == new_head and stale['evidenceHead'] == HEAD
assert 'reassess changed head' in stale['blockers']
updated = dict(approved, headRefOid=new_head)
for field, value in [('codeRabbit', dict(approved['codeRabbit'], commit_id=new_head)),
                     ('required', [dict(approved['required'][0], headRefOid=new_head)])]:
    assert 'stale ' + field in assess(updated, 1, new_head)['blockers']
    updated[field] = value
assert assess(updated, 0, new_head)['headRefOid'] == new_head

# Verify the exact nonempty list of protected checks, including every outcome.
required = approved['required'][0]
for checks, protection in [
        ([], []), ([], ['Public']), ([required, required], ['Public']),
        ([required], ['Public', 'Public']), ([required], ['Public', 'Other']),
        ([required], [' ']), ([dict(required, state='PENDING')], ['Public']),
        ([required, dict(required, name='B', state='FAILURE')], ['Public', 'B'])]:
    failure = dict(approved, required=checks, protection=dict(verified=True, required=protection))
    assert 'required checks' in assess(failure, 1)['blockers']
for blank in (' ', '\u200b', '\x00', '\ufe0f', '\u3164', '\u2800'):
    failure = dict(approved, required=[dict(required, name=blank)], protection=dict(verified=True, required=[blank]))
    assert 'required checks' in assess(failure, 1)['blockers']
for value in (False, 'true', 1):
    unverified = dict(approved, protection=dict(approved['protection'], verified=value))
    assert 'branch protection' in assess(unverified, 1)['blockers']

for field, value in [('state', 'CLOSED'), ('isDraft', True), ('isDraft', 0),
                     ('mergeable', 'UNKNOWN'), ('mergeStateStatus', 'BLOCKED')]:
    assert field in assess(dict(approved, **{field: value}), 1)['blockers']
combined = dict(held, isDraft=True, required=[dict(required, state='FAILURE')])
assert {'CHANGES_REQUESTED', 'isDraft', 'mergeStateStatus', 'required checks',
        'unresolved discussions'} <= set(assess(combined, 1)['blockers'])

# A check, a notice and the formal decision are three independent observations.
for decision in (None, '', ' ', '\u200b'):
    report = assess(dict(approved, reviewDecision=decision), 1)
    assert report['reviewDecision'] == decision
    assert report['blockers'] == ['missing formal approval'], report['blockers']
for field, value in [('check', 'FAILURE'), ('notice', 'WITHHELD'), ('blockingComments', [23])]:
    rabbit = dict(approved['codeRabbit'], **{field: value})
    assert assess(dict(approved, codeRabbit=rabbit), 1)['blockers']
for comments in ([21], [23, 23], [99]):
    conflict = dict(held, codeRabbit=dict(notice, blockingComments=comments))
    report = assess(conflict, 1)
    assert 'inconsistent notice' in report['blockers'] and not report['blockingDiscussions']
    assert report['unresolved'] == [22, 23]
for invalid in (None, 'UNKNOWN', 'APPROVED'):
    report = assess(dict(held, codeRabbit=dict(notice, notice=invalid)), 1)
    assert 'inconsistent notice' in report['blockers'] and not report['blockingDiscussions']

# Missing pages, repeated comment IDs and malformed resolutions cannot prove completion.
resolved = dict(comment_id=23, resolved=True, deferral=deferral)
cleared = dict(approved, threads=[resolved], totalThreads=1)
assert assess(cleared, 0)['unresolved'] == []
assert assess(dict(cleared, threads=[dict(comment_id=23, resolved=True)]), 2)['blockers']
assert assess(dict(cleared, threads=[dict(resolved, deferral=None)]), 0)['deferrals'] == {}
for rows, total in [([], 1), ([resolved], True), ([resolved, resolved], 2),
                    ([dict(resolved, resolved='false')], 1), ([dict(resolved, comment_id=True)], 1)]:
    assert 'incomplete discussions' in assess(dict(cleared, threads=rows, totalThreads=total), 1)['blockers']
for rows in ([resolved, threads[2]], [threads[2], resolved], [threads[2]]):
    report = assess(dict(held, threads=rows, totalThreads=2), 1)
    assert 'incomplete discussions' in report['blockers'] and not report['blockingDiscussions']
assert 'incomplete deferral 23' in assess(dict(cleared, threads=[dict(resolved, deferral={})]), 1)['blockers']

# Reject incomplete or ambiguous evidence before displaying a decision.
for key in approved:
    missing = approved.copy()
    del missing[key]
    assert assess(missing, 2)['blockers']
for damage in [dict(approved, threads={}), dict(approved, threads=[None]),
               dict(approved, codeRabbit=dict(approved['codeRabbit'], blockingComments={})),
               dict(approved, protection=dict(verified=True, required='Public')),
               dict(approved, required=[dict(required, bucket='fail')]),
               dict(approved, headRefOid='short')]:
    assert assess(damage, 2)['blockers']
assert assess(approved, 2, 'short')['blockers']
null_sha = '0' * 40
null_check = dict(required, headRefOid=null_sha)
null_notice = dict(approved['codeRabbit'], commit_id=null_sha)
all_null = dict(approved, headRefOid=null_sha, required=[null_check], codeRabbit=null_notice)
assert assess(all_null, 2, null_sha)['blockers']
assert assess(approved, 2, null_sha)['blockers']
for damage in [dict(approved, headRefOid=null_sha), dict(approved, required=[null_check]),
               dict(approved, codeRabbit=null_notice)]:
    assert assess(damage, 2)['blockers']
for first, second in [(new_head, HEAD), (HEAD, new_head), (HEAD, HEAD)]:
    failed = subprocess.run([REVIEW, '--head', first, '--head', second],
                            input=json.dumps(approved), text=True, capture_output=True)
    assert failed.returncode == 2, failed.stdout
    report = json.loads(failed.stdout)
    assert report['ready'] is False and report['mergePermission'] is False and report['blockers']
for malformed in ['{', '{"reviewDecision":"CHANGES_REQUESTED",' + json.dumps(approved)[1:]]:
    failed = subprocess.run([REVIEW, '--head', HEAD], input=malformed, text=True, capture_output=True)
    assert failed.returncode == 2 and 'Traceback' not in failed.stderr
    assert json.loads(failed.stdout)['ready'] is False

# A contradictory authority record must not allow a previously deferred finding to pass.
for value in [dict(deferral, limitation='\0'), dict(deferral, limitation=' \u200b '),
              dict(deferral, authorisedComment=23.0), dict(deferral, ownerRefused=True),
              dict(deferral, followUp='https://example.invalid/issues/123')]:
    assert 'incomplete deferral 23' in assess(dict(cleared, threads=[dict(resolved, deferral=value)]), 1)['blockers']
stale_notice = dict(notice, commit_id=new_head)
assert not assess(dict(held, codeRabbit=stale_notice), 1)['blockingDiscussions']

print('PASS review decisions, blockers, deferrals and head changes')
