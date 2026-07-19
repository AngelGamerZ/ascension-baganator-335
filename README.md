# Baganator335 for Ascension WoW

Baganator335 is an inventory, bank, and guild-bank addon suite for **Ascension WoW on the World of Warcraft 3.3.5a client**. It contains two addons that must be installed together:

- `Baganator335` provides the bag, bank, guild-bank, category, sorting, transfer, and configuration interfaces.
- `Syndicator335` tracks inventory data and provides search and tooltip information.

## Features

- Category and single-list inventory views
- Bag, personal bank, and guild-bank interfaces
- Searchable item data across known characters
- Configurable categories and category import/export
- Sorting and item-transfer helpers
- Character inventory tracking and tooltip counts
- Saved display profiles
- Optional replacement of Blizzard bag and guild-bank windows

## Requirements

- Ascension WoW
- World of Warcraft client version 3.3.5a
- Interface version `30300`

## Installation

1. Download or clone this repository.
2. Copy both `Baganator335` and `Syndicator335` into `Interface/AddOns/`.
3. Confirm these files exist:
   - `Interface/AddOns/Baganator335/Baganator335.toc`
   - `Interface/AddOns/Syndicator335/Syndicator335.toc`
4. Restart the client or reload the UI.

`Baganator335` requires `Syndicator335`; installing only one folder is not supported.

## Commands

- `/bag335`, `/bgn335`, or `/baganator335` opens or controls Baganator335.
- `/bag335 log` displays the Baganator335 diagnostic log.
- `/syn335` or `/syndicator335` provides Syndicator335 maintenance commands.

## Compatibility notes

The addon is designed specifically for Ascension's 3.3.5a client. Its current interface and diagnostics contain German text. In-client testing is recommended after client updates, particularly for bank, guild-bank, sorting, and transfer behavior.

## Project status and attribution

This repository contains the `*335` codebase, whose source headers describe it as an independent reimplementation for the 3.3.5a API. It is not affiliated with or endorsed by the upstream Baganator or Syndicator projects, Ascension, or Blizzard Entertainment.

The upstream Baganator project is maintained by plusmouse and is distributed separately under its own terms. No upstream source tree or internal comparison material is included in this repository.

No open-source license is currently granted by this repository. All rights are reserved unless the repository owner states otherwise.
