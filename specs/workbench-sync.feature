Feature: Sync Workbench items into a repo
  A repo lists the shared Workbench items it wants in workbench.json.
  The sync copies them into the repo as read-only files, records a hash of
  every copied file in workbench.lock.json, and can check later that nobody
  edited a copy by hand. The sync runs as a Fallout build target.

  Background:
    Given a Workbench checkout containing:
      | item                    |
      | skills/plain-english    |
      | skills/reviewing-a-pr   |
      | agents/story-writer.md  |
      | commands/new-issue.md   |
    And a target repo with a workbench.json

  Rule: Items are copied to the folders the repo configures

    Scenario: Default folders
      Given workbench.json lists "skills/plain-english", "agents/story-writer.md" and "commands/new-issue.md"
      When the sync runs
      Then ".agents/skills/plain-english/SKILL.md" exists in the repo
      And ".claude/agents/story-writer.md" exists in the repo
      And ".claude/commands/new-issue.md" exists in the repo

    Scenario: A skill is copied to every configured skills folder
      Given workbench.json lists "skills/plain-english"
      And skillsDirs is [".agents/skills", ".claude/skills"]
      When the sync runs
      Then the skill exists under ".agents/skills/plain-english"
      And the skill exists under ".claude/skills/plain-english"

    Scenario: A skill folder is copied whole
      Given "skills/reviewing-a-pr" contains a SKILL.md and a references folder
      When the sync runs with "skills/reviewing-a-pr" listed
      Then every file in the folder is copied, keeping its relative path

    Scenario: Dot-files are not part of an item
      Given "skills/plain-english" contains a ".DS_Store" file
      When the sync runs
      Then ".DS_Store" is not copied

  Rule: Copies are marked as read-only

    Scenario: Markdown files get a marker line
      When the sync copies a markdown file
      Then the copy contains the line "<!-- Synced from Fallout.Workbench. Edit it there, not here. -->"

    Scenario: The marker goes after frontmatter
      Given the source file starts with a frontmatter block
      When the sync copies it
      Then the marker is on the line after the closing "---"
      And the frontmatter is unchanged

    Scenario: Line endings are normalised
      Given the source file uses CRLF line endings
      When the sync copies it
      Then the copy uses LF line endings

  Rule: The config is validated before anything is written

    Scenario Outline: Invalid item name
      Given workbench.json lists "<item>"
      When the sync runs
      Then it fails with "not a valid item"
      And no file is written

      Examples:
        | item                 |
        | skills/Plain English |
        | agents/story-writer  |
        | patterns/some-thing  |
        | ../outside           |

    Scenario: Item missing from Workbench
      Given workbench.json lists "skills/does-not-exist"
      When the sync runs
      Then it fails with "not found in Workbench: skills/does-not-exist"
      And no file is written

    Scenario: Missing config
      Given the repo has no workbench.json
      When the sync runs
      Then it fails with "config not found"

    Scenario: Missing source
      When the sync runs without a Workbench checkout path
      Then it fails saying the source is required

  Rule: The lock file records what was copied

    Scenario: Lock file lists every copied file with its hash
      When the sync runs
      Then "workbench.lock.json" lists each copied file by relative path
      And each entry holds the SHA-256 of the file as written

    Scenario: Output is stable
      Given the sync has run once
      When the sync runs again with no changes in Workbench
      Then no file is written
      And "workbench.lock.json" is byte-for-byte unchanged

    Scenario: A changed item is rewritten
      Given the sync has run once
      And "skills/plain-english" changed in Workbench
      When the sync runs
      Then only the changed files are written

  Rule: Items the repo no longer wants are removed

    Scenario: An item is dropped from workbench.json
      Given the sync has copied "skills/reviewing-a-pr"
      And the item is removed from workbench.json
      When the sync runs
      Then its files are deleted
      And its folder is deleted once empty
      And its entries are gone from "workbench.lock.json"

    Scenario: Files the sync did not write are left alone
      Given the repo has its own skill at ".agents/skills/local-skill"
      When the sync runs
      Then ".agents/skills/local-skill" is untouched

  Rule: Check mode finds hand-edited copies

    Scenario: Everything matches
      Given the sync has run
      When the check runs
      Then it succeeds
      And it writes nothing

    Scenario: A copy was edited
      Given the sync has run
      And someone edited ".agents/skills/plain-english/SKILL.md"
      When the check runs
      Then it fails
      And it reports "edited: .agents/skills/plain-english/SKILL.md"
      And it tells the user to change the file in Workbench

    Scenario: A copy was deleted
      Given the sync has run
      And someone deleted a copied file
      When the check runs
      Then it fails and reports "missing: <path>"

    Scenario: Check needs no Workbench checkout
      When the check runs without a Workbench checkout path
      Then it runs using the lock file alone

  Rule: The sync runs as a Fallout target

    Scenario: A repo opts in by adding the component
      Given the repo's build implements the Workbench sync component
      Then the build exposes a sync target and a check target
      And both read workbench.json from the repo root

    Scenario: A scheduled workflow opens a PR
      Given the repo calls the reusable sync workflow on a schedule
      When Workbench has changed items the repo uses
      Then a pull request is opened from the branch "workbench-sync"
      And the next run replaces that branch

    Scenario: No change, no PR
      When the scheduled sync finds nothing to write
      Then no pull request is opened
