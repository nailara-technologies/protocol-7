# Settings & Statistics Zenka Architecture

## Core Principle: Privacy-First Configuration

Protocol-7 maintains strict separation between:
- **Impersonal data**: Improves the network globally, no user identification
- **Personal data**: User-specific preferences, minimal sharing

```
┌─────────────────────────────────────────────────────────────┐
│                    USER DEVICE                              │
│  ┌─────────────────┐      ┌─────────────────────────────┐  │
│  │ Personal Layer  │      │ Impersonal Contribution     │  │
│  │ (local only)    │      │ (anonymized to network)     │  │
│  │ ─────────────── │      │ ─────────────────────────── │  │
│  │ • Exact prefs   │      │ • Efficiency patterns       │  │
│  │ • Private data  │      │ • Visual theme popularity   │  │
│  │ • Local config  │      │ • Workflow optimizations    │  │
│  │ • Personal keys │      │ • Performance metrics       │  │
│  └────────┬────────┘      └──────────────┬────────────────┘  │
│           │                              │                   │
│           │  [minimal diff sync]         │  [anonymized]     │
│           │                              │                   │
└───────────┼──────────────────────────────┼───────────────────┘
            │                              │
            ▼                              ▼
┌─────────────────────────────────────────────────────────────┐
│              NETWORK BRANCH (closest proximity)             │
│  ┌─────────────────────────────────────────────────────┐    │
│  │  Inherited Defaults (from deduplication tree)       │    │
│  │  ─────────────────────────────────────────────      │    │
│  │  • Default visual theme based on node culture       │    │
│  │  • Optimized workflow patterns for app types        │    │
│  │  • Efficiency-tuned defaults from aggregate stats   │    │
│  │  • Community-validated configurations               │    │
│  └─────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────┘
```

## Settings Zenka (`settings`)

### Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    SETTINGS ZENKA                           │
├─────────────────────────────────────────────────────────────┤
│  LAYERS (local priority, inheritance fallback):             │
│                                                             │
│  1. PERSONAL (user.local.settings.*)                        │
│     ├── Explicit user choices                               │
│     ├── Overrides for defaults                              │
│     └── Never leaves device                                 │
│                                                             │
│  2. BRANCH (branch.defaults.settings.*)                     │
│     ├── Inherits from network deduplication                 │
│     ├── Local community preferences                         │
│     └── Synced from parent branches                         │
│                                                             │
│  3. NETWORK (dedup.tree.defaults.*)                         │
│     ├── Global optimizations                                │
│     ├── Type-based efficiency patterns                      │
│     └── Improved by statistics aggregation                  │
└─────────────────────────────────────────────────────────────┘
```

### Resolution Order

```perl
## Settings lookup follows waterfall ##

sub settings.get {
    my $key = shift;

    # 1. Check personal (local only)
    return $personal{$key} if exists $personal{$key};

    # 2. Check branch defaults (from network)
    return $branch_defaults{$key} if exists $branch_defaults{$key};

    # 3. Check network defaults (from dedup tree)
    return $network_defaults{$key} if exists $network_defaults{$key};

    # 4. Hardcoded fallback
    return $hardcoded_defaults{$key};
}
```

### Minimal Diff Sync

Users only share what differs from branch defaults:

```
Full Configuration:
  ┌─────────────────────────────────────┐
  │ 1000+ settings with values          │
  │ (theme, keybindings, workflows,     │
  │  visual preferences, etc.)          │
  └─────────────────────────────────────┘

Diff Sync (what user shares):
  ┌─────────────────────────────────────┐
  │ Only 5-10 personal overrides:       │
  │ {                                   │
  │   "terminal.opacity" => 0.95,       │
  │   "editor.font" => "Fira Code",     │
  │   "workflow.sidepanel" => "left"    │
  │ }                                   │
  │ (anonymized, no user ID attached)   │
  └─────────────────────────────────────┘
```

### Open decision : file naming signals who writes [ owner 2026-11-21 ]

today `cfg/` files carry no extension [ hand-maintained, signed ] while the host
overlays are `/etc/protocol-7/host-config/<zenka>.cfg`. an extension could mark
files that zenki write themselves [ `.cfg`, `.ncfg` or similar ] apart from files only
people edit -- e.g. screen-setup's dpi `persist` writes `host-config/screen-setup.cfg`.
decided together with the settings zenka, once the whole tree is in view ; until then
the existing names stay [ `cfg/desktop` has no extension, host overlays keep `.cfg` ].

candidate for a yaml variant [ owner 2026-11-21, checked with `harmony` ] :
`.7y` [ TRUE ] for the readable p7 yaml variant, `.7YX` [ TRUE ] for the same
content wrapped as a base32 encoded xz archive ; `.7Y` is TRUE as well, `.7yX` is
FALSE -- so lowercase marks the readable form, uppercase the wrapped one.
the extension is also the reader's unwrap instruction : for `.7y` verify the
signature footer, then strip it and the `## [:< ##` header and parse the yaml in
between ; for `.7YX` verify, base32 decode, xz decompress, then parse as `.7y`.
stripping follows the check, it never replaces it.
unlike today's configs the extension declares the type even WITHOUT header and
footer [ a fresh export, a file in transit, a copy outside the tree ] : the reader
then parses directly and treats the file as unsigned. the envelope adds context and
trust ; it is no longer the only carrier of the type.

## Statistics Zenka (`statistics`)

### Data Classification

```
┌─────────────────────────────────────────────────────────────┐
│              IMPERSONAL (safe to aggregate)                 │
├─────────────────────────────────────────────────────────────┤
│  APPLICATION EFFICIENCY                                     │
│  ├── Time-to-completion for task types                      │
│  ├── Error rates by workflow pattern                        │
│  ├── Resource usage by application class                    │
│  └── Optimization opportunities                             │
│                                                             │
│  VISUAL PREFERENCES (anonymized patterns)                   │
│  ├── Theme popularity by context                            │
│  ├── Color scheme effectiveness                             │
│  ├── Layout preference distributions                        │
│  └── Animation/transition timing                            │
│                                                             │
│  NETWORK HEALTH                                             │
│  ├── Routing efficiency patterns                            │
│  ├── Cache hit rates by content type                        │
│  ├── Synchronization latency distributions                  │
│  └── Topology optimization metrics                          │
│                                                             │
│  DEDUPLICATION TREE IMPROVEMENT                             │
│  ├── Common semantic clustering patterns                    │
│  ├── Reference strength by content category                 │
│  ├── Optimal 7-bit slice boundaries                         │
│  └── Tree balancing efficiency                              │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│              PERSONAL (never leaves device)                 │
├─────────────────────────────────────────────────────────────┤
│  • Specific file names and content                          │
│  • Exact user identity                                      │
│  • Private keys and credentials                             │
│  • Personal communication content                           │
│  • Exact timestamps of user activity                        │
│  • Unique device identifiers                                │
└─────────────────────────────────────────────────────────────┘
```

### Aggregation Model

```
Local Aggregation (per device):
  ┌─────────────────────────────────────┐
  │ Raw events:                         │
  │ • Opened file "project_idea.txt"    │
  │ • Used editor for 45 minutes        │
  │ • Changed theme to "ocean_dark"     │
│ • Error occurred in workflow X        │
  └─────────────────────────────────────┘
          ↓
  Anonymization & Bucketing:
  ┌─────────────────────────────────────┐
  │ {                                   │
  │   app_type: "text_editor",          │
  │   duration_bucket: "30-60min",      │
  │   theme_category: "dark_blue",      │
  │   error_pattern: "workflow_X_type_A"│
  │   (no file names, no user ID)       │
  │ }                                   │
  └─────────────────────────────────────┘

Branch Aggregation (community level):
  ┌─────────────────────────────────────┐
  │ Combined from 50 devices:           │
  │ • 70% prefer dark themes            │
  │ • Editor workflows: pattern_A 45%,  │
  │   pattern_B 30%, pattern_C 25%      │
  │ • Optimal cache size: 512MB         │
  │ • Common semantic clusters found    │
  └─────────────────────────────────────┘
          ↓
  Deduplication Tree Update:
  ┌─────────────────────────────────────┐
  │ New defaults propagated:            │
  │ • default.theme = "dark_blue"       │
  │ • default.editor.workflow = "A"     │
  │ • default.cache.size = 512MB        │
  │ • tree.clusters.updated = [list]    │
  └─────────────────────────────────────┘
```

## Inheritance Flow

### How Defaults Improve

```
┌─────────────────────────────────────────────────────────────┐
│                CONTINUOUS IMPROVEMENT CYCLE                 │
└─────────────────────────────────────────────────────────────┘

        ┌─────────────┐
        │   USERS     │
        │  (local)    │
        └──────┬──────┘
               │
               │ Use applications
               │ Generate efficiency data
               │ (anonymized locally)
               ▼
        ┌─────────────┐
        │ STATISTICS  │
        │   ZENKA     │
        │  (branch)   │
        └──────┬──────┘
               │
               │ Aggregate patterns
               │ Identify optimizations
               │ Calculate new defaults
               ▼
        ┌─────────────┐
        │  NETWORK    │
        │ DEDUP TREE  │
        │  (global)   │
        └──────┬──────┘
               │
               │ Update default configurations
               │ Optimize semantic clustering
               │ Improve routing patterns
               ▼
        ┌─────────────┐
        │  SETTINGS   │
        │   ZENKA     │
        │  (branch)   │
        └──────┬──────┘
               │
               │ Propagate improved defaults
               │ Users inherit better configs
               │ Minimal diff maintained
               │
               └─────────────────────────┐
                                         │
        ┌─────────────┐                  │
        │   USERS     │◄─────────────────┘
        │  (inherit)  │
        │ Better      │
        │ defaults!   │
        └─────────────┘
```

### Example: Visual Theme Optimization

```
Week 1:
  ┌─────────────────────────────────────┐
  │ New user joins branch               │
  │ Receives default: "light_theme"     │
  │ User switches to "dark_teal"        │
  │ (diff: 1 setting)                   │
  └─────────────────────────────────────┘

Week 2-4:
  ┌─────────────────────────────────────┐
  │ Statistics zenka aggregates:        │
  │ • 60% of users override to dark     │
  │ • 40% keep light default            │
  │ • "dark_teal" most popular          │
  └─────────────────────────────────────┘

Week 5:
  ┌─────────────────────────────────────┐
  │ Branch default updated:             │
  │ • default.theme = "dark_teal"       │
  │ New users inherit better default    │
  │ Existing users: no change needed    │
  │ (their diff now smaller or zero)    │
  └─────────────────────────────────────┘

Week 6+:
  ┌─────────────────────────────────────┐
  │ More users satisfied with default   │
  │ Fewer personal overrides needed     │
  │ Less data to sync                   │
  │ Better out-of-box experience        │
  └─────────────────────────────────────┘
```

## Implementation Modules

### Proposed Module Structure

```
src/
├── settings/                           # Settings zenka core
│   ├── settings                        # Main zenka module
│   ├── settings.get                    # Get setting with inheritance
│   ├── settings.set                    # Set personal setting
│   ├── settings.sync                   # Sync diff to branch
│   ├── settings.inherit                # Inherit from branch/network
│   ├── settings.validate               # Validate setting values
│   └── settings.defaults               # Default value management
│
├── statistics/                         # Statistics zenka core
│   ├── statistics                      # Main zenka module
│   ├── statistics.collect              # Collect local events
│   ├── statistics.anonymize            # Anonymize data locally
│   ├── statistics.aggregate            # Aggregate at branch level
│   ├── statistics.analyze              # Identify patterns
│   ├── statistics.contribute           # Contribute to dedup tree
│   └── statistics.report               # Generate privacy-safe reports
│
└── settings.cmd.*                      # User commands
    ├── settings.cmd.get
    ├── settings.cmd.set
    ├── settings.cmd.list
    ├── settings.cmd.reset
    ├── settings.cmd.diff               # Show personal diff
    └── settings.cmd.inherit            # Force re-inheritance
```

### Configuration Example

```yaml
# cfg/zenki/settings/zenka.v7
.:[ 'settings' configuration zenka ]:.

modules.load = protocol settings settings.get settings.set \
               settings.sync settings.inherit settings.validate

# Privacy settings
settings.privacy.level = high
settings.personal.sync_enabled = true
settings.personal.sync_anonymized_only = true
settings.personal.min_diff_threshold = 5  # Only sync if >5 diffs

# Inheritance chain
settings.inheritance.chain = personal,branch,network,hardcoded

access.cmd.usr.cube = get set list reset diff inherit

[load_modules:<modules.load>]
[init_modules]
[zenka.loop]
```

```yaml
# cfg/zenki/statistics/zenka.v7
.:[ 'statistics' analytics zenka ]:.

modules.load = protocol statistics statistics.collect \
               statistics.anonymize statistics.aggregate \
               statistics.analyze statistics.contribute

# What to collect
statistics.collect.efficiency = true
statistics.collect.visual_prefs = true
statistics.collect.workflow_patterns = true
statistics.collect.error_patterns = true

# Privacy boundaries
statistics.privacy.max_resolution = 10_minutes  # Bucket time
statistics.privacy.min_users_before_aggregate = 5
statistics.privacy.no_identifiers = true
statistics.privacy.k_anonymity = 5

access.cmd.usr.cube = report status opt-out

[load_modules:<modules.load>]
[init_modules]
[zenka.loop]
```

## Benefits

### Privacy

```
✓ Personal data never leaves device
✓ Impersonal data cannot be traced to users
✓ Aggregate statistics require minimum user counts
✓ Diff-based sync minimizes data exposure
✓ User can opt out of any statistics contribution
```

### Efficiency

```
✓ Good defaults reduce configuration burden
✓ Inherited settings improve over time
✓ Less data to sync (only diffs)
✓ Community-validated configurations
✓ Automatic optimization through aggregation
```

### Network Health

```
✓ Deduplication tree improves from real usage
✓ Routing optimized for actual patterns
✓ Visual themes match community preference
✓ Workflows evolve toward efficiency
✓ Self-tuning without central authority
```

## Integration with Existing Zenki

```
┌─────────────────────────────────────────────────────────────┐
│              EXISTING INFRASTRUCTURE                        │
├─────────────────────────────────────────────────────────────┤
│  set-up zenka                                               │
│  ├── Initial system configuration                           │
│  └── → Delegates to settings zenka for defaults             │
│                                                             │
│  configure zenka                                            │
│  ├── Runtime configuration changes                          │
│  └── → Uses settings.get/settings.set                       │
│                                                             │
│  amos-term                                                  │
│  ├── Terminal interface                                     │
│  └── → Inherits visual preferences from settings            │
│                                                             │
│  data zenka                                                 │
│  ├── Storage and SHM                                        │
│  └── → Settings stored locally, statistics aggregated       │
└─────────────────────────────────────────────────────────────┘
```

---

*Privacy-preserving configuration through inheritance and minimal diffs.*

#,,,,,,..,,..,...,...,,..,,.,,,,.,,,,,,.,,,,,,..,,...,...,.,,,.,.,...,,..,..,,
#HBOJ3GMRSG7OWF7KWEK3773XRRFC6YYN6KXWR6QDHHONQAXGPCFFFLXWVWZATSE5N7AZ6CILMJZMQ
#\\\|5YD35XAP4GDTKME3SEFBBJ6T6IQOITTCZYY5I7AJAMKX46KE4CC \ / AMOS7 \ YOURUM ::
#\[7]ELOJBBC3DWCU3HEKNQWEM2ZQPLIJHXQGCIJX7P6VKN5RONIMYEDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## Settings as intermediary : config plugins and a settings channel [ owner 2026-12-22 ]

the settings zenka sits between whoever changes a setting and the files and hosts that carry it :

- **writer plugins** : one plugin per target writes the native config file of a zenka or tool [ protocol-7-menu menus, ticker colors, login-screen, gtk \ web css ]. consumers never write each other's config.
- **sync over a settings channel** : the categorized channels zenka gets a `settings` category. a change is published once and every host of the owner receives it through the existing lanes [ async of other lanes, small packets ], instead of a separate sync path. the `settings.sync` minimal diff above travels on that channel.
- **first settings** : the global display pair
  - ui scale [ font sizes ]
  - fluorescent overlay intensity and hue offset [ slider position s stored, intensity = s ^ 2.2, blends in OKLab \ OKLCH ]
- **set from** : the login-screen before login, a protocol-7-menu provider after login. both send to the settings zenka, which writes through the plugins and publishes on the channel.
- **first consumers** : the ticker [ src/ticker.calc_colors, its outline hue rotation stays ], then the protocol-7-menu menus when their dynamic font size rewrite happens, with color in the same pass.
- **lossless desktop recreatability** : every setting passes through the settings zenka and its writer plugins, so the complete desktop state [ scale, colors, menus, window rules, tool configs ] is one native record per user. a new or rebuilt host, or the standby disk of the main \ standby alternation, receives it over the settings channel and the plugins rewrite every config file : the desktop comes back exactly, without copying files by hand.

#,,.,,,,.,.,,,.,.,,..,,,.,.,.,,.,,.,,,,..,.,.,..,,...,..,,..,,.,,,.,,,,.,,..,,
#GRWKSDBJGXYBYGKKYGMTF3AEWM33FP74TINSYMAPVUOMQKLQ7IXUKEHA6IRLNGJMVBEBXUVZPV4NI
#\\\|6D5FIWZZS7KTP66DDBMNQBWA6TYLWEAK65DKNX77TKKTUDMYV3W \ / AMOS7 \ YOURUM ::
#\[7]LM7MAGOHURUGD3FROXAM243JKFSW2PHH4CE6RZBT3PUM5OOR6SBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
