# GitHub Activity implementation

Keep the dock compact and use the existing GitHub CLI session. Each phase should
work on horizontal and vertical docks, in Slim, and with a light or dark theme.

1. **Inbox and reviews.** Show unread notifications with reasons, assigned
   issues, PR review decisions, draft state, change size, checks and conflicts.
   Keep the annual calendar and push suggestions. Support disabling Inbox,
   preserve organization exclusions and isolate notification errors.
2. **Actions and dock indicators.** Fetch workflows on demand for selected
   repositories. Link to failed jobs and logs. Prioritize failures, review
   requests and unread items without counting the same PR twice. Let users
   choose which events deserve desktop notifications.
3. **Triage.** Add repository and reason filters, unresolved review threads,
   account-specific read actions and issue management. Only change GitHub
   state on explicit user actions. Show permission errors inline and confirm
   destructive operations or workflow reruns.
4. **Favorites and activity.** Add pinned repositories, releases, contribution
   trends and traffic where available. Cache by account and organization
   filter, observe API limits and show the last successful update.
5. **Local projects.** Match registered projects by remote and branch, show
   working tree status and ahead/behind counts, and link to checks, workflows and comparisons.

Test each phase with empty data, permission errors, many items, a changed
account and an excluded organization. Use synthetic fixtures for visual tests.
