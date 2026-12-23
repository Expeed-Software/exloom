---
name: maintaining-reference-docs
description: Used by /exloom-setup and starting-a-project to write a repository's database, API and data-model docs from its code. Not used during a branch; there the builder updates any doc its change makes untrue. Not for READMEs, specs, plans or changelogs.
---

# Maintaining Reference Docs

Reference docs describe the system as it is. This skill says how to write them from the code. Once they exist they are kept true like any other file: a change that makes a doc untrue updates it in the same branch, and the review checks that.

## Where they live

| Doc | Directory | Written from |
|---|---|---|
| Database | `docs/db/` | migrations |
| API | `docs/api/` | the OpenAPI document, else controllers and routes |
| Data model | `docs/data-model/` | ORM entities and models |
| Architecture | `docs/architecture/` | people, never derived |

A repository that already keeps its docs elsewhere keeps them there; write into its folders, matching their headings.

A commit that touches only Markdown files under `docs/` keeps an earlier review approval. Any other file there, a diagram included, needs review.

## Writing derived docs

Read the source of truth; never write from memory or from the plan. No generator scripts.

- **Database.** Apply the migrations in order and describe the end state, not the history. Per table: its purpose, columns with type, nullability and default, keys, indexes, foreign keys with their on-delete rule, enumerated values, and the migration that last changed it. A dropped table is removed, not marked deprecated.
- **API.** Per endpoint: method and path, what it does, who may call it, parameters and body fields with types, status codes and response shapes, and what the signature does not say (pagination, idempotency, side effects). If the doc is generated elsewhere, link to it and document only what it lacks.
- **Data model.** Per entity: what it represents, fields and identity, relationships with cardinality and ownership, the invariants the code enforces, and the table it is stored in.

Never include what you inferred: if the code does not say whether a field may be null, write that it is unspecified. Leave out private helpers and copies of the code.

## Architecture

Hand-written. Update only the paragraph or component list a change touches — a new service, integration, queue or boundary. Never regenerate it or draw diagrams automatically.

If an existing doc is badly wrong outside your change, tell the user and leave it; fixing it is its own change.

## /exloom-setup on an existing codebase

When the repository has the code for a derivable doc and none of the docs, setup asks once whether to create them. On yes, write the database, API and data-model docs from the code on the current branch, as their own commit. On no, create nothing and do not ask again. Setup never creates architecture docs.
