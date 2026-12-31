---
name: navvie-publish
description: Use for Navvie Draught publication safeguards, source provenance, pushing branches and tags, posting issues, pull requests or attachments, blocked reviews and post-merge ticket checks.
---

# Review a contribution for publication

Require explicit owner approval for each action, its exact content and destination. Permission to push a branch does not cover a tag, issue, pull request, attachment, merge or release. Loading this skill or passing checks grants no permission. If authority or evidence is unclear, stop the affected action.

## Review what would leave the machine

Publish source only. Require independent review of the exact contribution, including revisions to previously approved files. Never upload original Sketchboard material, excerpts, archives or derivatives, even to a private service. Keep host sources, private registers, local paths, settings, binaries and verification evidence local.

- For each change, including examples and third-party assets, verify provenance, copyright, permission to redistribute and licence compatibility with [GPL-3.0-or-later](../../../licensing/README.md). Preserve [credits and notices](../../../src/THIRD-PARTY.md). Reject missing or conflicting evidence. The guard detects unchanged registered files even after renaming. Review edits and excerpts separately.
- Inspect issue and pull request text, attachments and metadata separately. Check what automation will expose in build outputs, logs and artifacts before triggering it. Share only reviewed public summaries. Withhold unsafe material and stop any action that would disclose it. The Git hook cannot review these channels.

## Before a push

1. Confirm [public verification](../../../src/VERIFICATION.md#github-actions) has merged and passed on the current `main` commit. From the reviewed worktree, compare the staged diff, committed changes and every outgoing ref with the approved scope. Inspect intermediate commits, messages, deleted content, tag targets and annotated tag messages. A clean tip can hide an earlier leak.
2. Follow the [publication guard checks](../../../tools/README.md#guard-the-public-repository). Verify the active executable pre-push hook against the reviewed guard, the pinned policy and register digests, and each path and mode against the independently approved inventory. Never generate the inventory from the candidate. Obtain independent approval for each new guide before its first push.
3. Require `git remote get-url --push --all origin` to return only the exact approved URL. Check destination refs separately. For each outgoing branch or tag, set `revision` to the full reviewed object ID, preserving annotated tag objects. Run `tools/check-publication --check "$revision"`. Require exit zero and a fresh `PASS publication` for each object. Stop on any missing, inactive or mismatched safeguard. Never bypass the hook.
4. Recheck scope and approvals if anything changes. Repeat affected checks before proceeding. Push only authorised objects to their reviewed refs through the active hook. Verify the remote IDs and published diff.

## Before requesting another review

On the current head, [assess the review evidence](../../../tools/README.md#assess-a-blocked-review) to identify the blocking thread. Read required checks, the formal review decision, CodeRabbit’s approval notice, unresolved threads, mergeability and branch protection together. A green check can coexist with `CHANGES_REQUESTED`. If the notice and discussions disagree, investigate before requesting another review.

For a deferral, require a linked follow-up ticket, documented limitation, explicit owner acceptance of the risk and explicit authority to resolve that thread. Verify each against the original records. Apply the opening approval rule to any public reply. Never bulk-resolve, dismiss a review or weaken branch protection.

Always recheck formal approval, branch protection, required checks, the CodeRabbit notice, unresolved threads and merge state against the same head. These can change even when the commit is unchanged. If the head changed, reassess all evidence. Report technical readiness separately from permission to merge.

## After a merge

After every confirmed merge, including one performed directly by the owner, refresh each intended ticket. Compare the first-parent diff and [verification evidence](../navvie-verify/SKILL.md#report-each-check) with every acceptance criterion. A mention alone proves neither delivery nor permission to close.

Use the [read-only delivery assessment](../../../tools/README.md#assess-ticket-delivery) to check coverage. Report the merge commit, tree, relevant changes, tested revisions, supporting results, evidence gaps, outstanding requirements or accepted limitations and live ticket state together. Flag verified work still open and inconsistencies on closed tickets.

Leave partial, disputed or unverified work open. Close a fully verified open ticket as completed only with explicit authority for that ticket. Recheck its state after any authorised closure. Report all direct dependents, the prerequisite closed and each dependent’s remaining prerequisites. An empty list grants no implementation authority. If cleanup was requested, follow [task worktree retirement](../navvie-worktree/SKILL.md#retire-a-task-worktree).

## Practise with synthetic examples only

| Fictional proposal | Decision |
| --- | --- |
| A station icon has no known creator or licence. | Reject for missing provenance. Obtain verifiable rights before reconsidering. |
| A contributor translates a restricted drawing routine into Pascal. Its digest changes. | Reject the derivative even if preflight passes. |
| A branch adds a binary disguised as source, then deletes it. | Reject the outgoing history. Deleting the file leaves the earlier blob reachable. |
| The approved hook exists, but Git looks in an empty hooks directory. | Treat this as a missing hook. Stop before pushing. |

Run `python3 -B tools/test_publication.py` for the [offline receiver tests](../../../tools/test_publication.py). Require exit zero, the expected refusals and an unchanged receiver after rejected pushes. The missing hook is tested by preflight alone. The first two decisions require human review.
