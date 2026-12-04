# User Admin

Task #4 (Ruby): user registration, login and a user management table with block, unblock and delete.

Rails 8.1, PostgreSQL, Hotwire (Turbo + Stimulus), Bootstrap 5 and Bootstrap Icons. Authentication comes from the Rails authentication generator (`has_secure_password` and DB-backed sessions).

## How it works

- **Unique e-mail.** The database enforces it with the unique index `index_users_on_lower_email_address` on `lower(email_address)`. The app has no uniqueness validation. Registration catches `ActiveRecord::RecordNotUnique` and shows "E-mail is already registered".
- **Check before every request.** Every request except login and registration loads the session and its user from the database. If the user was deleted (the foreign key cascade removes their sessions) or blocked, they go to the login page with a message.
- **Table.** Sorted by last seen, newest first. The leftmost column has checkboxes, and the header checkbox selects or deselects all rows. The toolbar has Block (with text), Unblock (icon) and Delete (icon). It is always visible, and its buttons are disabled when nothing is selected. Rows have no buttons.
- **Deleting is real.** It runs `DELETE FROM users`, so a deleted user can register again with the same e-mail.
- Any non-empty password works, even one character.
- **Blocked while watching.** Nothing polls the server, so a user who gets blocked from another browser can keep looking at the list. Their next request (Block, Unblock, Delete, a chat question, a reload) is checked on the server, is not executed, and sends them to the login page with "Your account is blocked."

## AI assistant (parts 2 and 3)

The chat panel next to the table answers questions about the users and can control the table.

- The model never sees the user table. It gets five tools and the database does all counting: `count_users`, `list_users` (sorted, paginated, with an exact total), `group_users` (by status, job position, e-mail domain, last-seen month or year), `select_users_in_table` (ticks checkboxes) and `filter_table` (shows only matching rows).
- Filters are structured (`UserFilter`): status, PostgreSQL regexes on name, e-mail and job position (and their negations), ids, a last-seen range. The model never writes SQL; every value is a bound parameter. A bad regex or an unknown field comes back to the model as an error.
- The assistant can't block or delete anyone. It only selects; a person presses the button.
- The history is stored in `chats.messages`, so follow-up questions ("how many of them are blocked?") work.
- Provider: any OpenAI-compatible Chat Completions API. The default is the free Google Gemini tier. Models are tried in order and the next one is used when one is overloaded (503) or out of quota (429).

Environment variables (see `.env.example`):

| Variable | Default |
|---|---|
| `AI_API_KEY` | required, free key from https://aistudio.google.com/apikey |
| `AI_BASE_URL` | `https://generativelanguage.googleapis.com/v1beta/openai/` |
| `AI_MODELS` | `gemini-3.5-flash-lite,gemini-3.1-flash-lite,gemini-3.5-flash` |
| `AI_REASONING_EFFORT` | `medium` |

## Run locally

```bash
bundle install
cp .env.example .env    # put your AI_API_KEY there
bin/rails db:prepare   # creates the DB, loads the schema and seeds users from db/seeds/users.json
bin/rails server
```

All seeded users have the password `password`. To use another one, run `SEED_PASSWORD=... bin/rails db:seed`.

`bin/rails db:seed` replaces **all** users with the ones from `db/seeds/users.json`.

## Tests

```bash
bin/rails test
bin/rubocop
```

## Deploy (Render)

`render.yaml` is a Render Blueprint: a Docker web service and a free PostgreSQL database. On the first boot `bin/docker-entrypoint` runs `db:prepare`, which creates the schema and seeds the users. Set `AI_API_KEY` in the service's environment.

## Demo video

`script/demo_video/record.js` (Playwright) records the whole scenario with a visible cursor: registration, login, AI questions, AI selection and filter, block and unblock, a second browser blocking the user, select all and block, and the unique index.

```bash
cd script/demo_video && npm install
BASE_URL=https://your-app.onrender.com DATABASE_URL="postgres://..." node record.js
```

The run blocks every user, so reseed afterwards: `bin/rails db:seed`.

## Show the unique index

```sql
\d users
-- or
SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'users';
```
