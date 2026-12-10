---
name: tuicr
description: Read and address code review comments the user left in tuicr (local review TUI). Use when the user mentions tuicr, tuicr comments/review, or asks to address/fix their review comments.
---

# Addressing tuicr review comments

tuicr persists review sessions on disk. Use the `tuicr review` CLI to read and
update them; never open the TUI yourself.

## Workflow

1. Find the session (run inside the repo):
   ```bash
   tuicr review list          # sessions for this checkout
   tuicr review list --all    # if nothing shows up
   ```
   If several sessions match, pick the most recently updated one or ask the user.

2. Read the comments:
   ```bash
   tuicr review comments --session <slug>
   ```
   Each comment has an id, file, line (or range), side, optional type, and text.
   - `side: old` means the comment is on a removed line.
   - A comment with no file is a review-level comment.

3. Fix each comment in the code.

4. Close the loop for each comment:
   - Fixed: `tuicr review delete --session <slug> --comment-id <id>`
   - Needs discussion or not done: reply instead of deleting:
     ```bash
     tuicr review add --session <slug> --username "Claude" \
       --target-file path/to/file --line N "reply text"
     ```
     Always pass `--username` so agent comments look different from the user's.
   - Never delete a comment you did not address.

5. Never run `tuicr review clear` or `clearc` unless the user asks.

Finish by summarizing which comments were fixed, replied to, or skipped.
