---
name: go-cmd-completion
description: Add dynamic shell completion to Go CLIs built with spf13/cobra. Use when a Cobra command must complete positional args or flag values that are IDs, enums, or data from a service, or when the user asks how Cobra completion works, how to wire ValidArgsFunction or RegisterFlagCompletionFunc, or why TAB offers wrong candidates.
---

# Go Cmd Completion

This skill adds dynamic shell completion to Cobra CLIs. It covers:

- `ValidArgsFunction` for positional args
- `RegisterFlagCompletionFunc` for flag values
- Dispatcher closures for commands with positional args of different types
- Directives that control shell behavior
- Local verification with the hidden `__complete` command

Read `examples/completion.go` before you write a completer. It is the reference implementation from the `connections` repository, file `cmd/cli/completion.go`.

## 1. Select the mechanism

| Situation | Mechanism | Typical directive |
|---|---|---|
| Positional arg is a local file path | No code. Cobra uses shell file completion. | none |
| Positional arg is a fixed list, such as `source` or `target` | `ValidArgsFunction` with a prefix filter | `NoFileComp` |
| Positional arg comes from a service, an index, or a config store | `ValidArgsFunction` plus a service call | `NoFileComp`, `Default` on error |
| Each position holds a different type | Dispatcher closure that switches on `len(args)` | per position |
| A flag value needs candidates | `RegisterFlagCompletionFunc` | `NoFileComp` |
| Only files with given extensions, or only directories | `FilterFileExt` or `FilterDirs` | filter directive |
| The value continues with `/` or `:` | `NoSpace` | `NoSpace` plus `NoFileComp` |

## 2. Rules for every completer

1. **Filter in Go.** Compare each candidate with `strings.HasPrefix(candidate, toComplete)`. Bash also filters with `compgen`, but Go filtering keeps large lists fast and keeps `__complete` output readable.
2. **Return `NoFileComp` with your own candidates.** Without this directive, the shell adds local file names next to IDs.
3. **Check position first.** Return before any network or disk call when `len(args)` is wrong.
4. **Do not write to stdout.** The shell reads stdout as the candidate list. Send debug text to stderr or delete it.
5. **Degrade on error.** Return `Default` or `NoFileComp` when a service call fails. `Error` removes every candidate and shows nothing useful.
6. **Assume no cache.** Each TAB press starts a new process. Keep a call under one to two seconds and set a timeout on remote calls.
7. **Use `value\tdescription`.** A tab separates the value from the note. Bash drops the note. Prefer `cobra.CompletionWithDesc(value, note)`.
8. **Validate args separately.** Completion does not check input. Add `Args: cobra.ExactArgs(n)` or `cobra.OnlyValidArgs`. `OnlyValidArgs` checks `ValidArgs`, not the completion function.

## 3. Free behavior

`Execute()` adds a `completion` subcommand. It prints a script for bash, zsh, fish, or PowerShell. With the script sourced, the shell completes:

- command names, for example `mycli res<TAB>` lists `resolve-missing` and other `resolve-*` commands
- flag names, for example `--js<TAB>` gives `--json`
- file paths for positional args that have no `ValidArgsFunction`

Set `rootCmd.CompletionOptions.HiddenDefaultCmd = true` to hide this command in help output.

## 4. Positional args: ValidArgsFunction

Signature, type `cobra.CompletionFunc`:

```go
func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective)
```

| Element | Meaning |
|---|---|
| `args` | Positional words already accepted. Flags do not appear here. |
| `toComplete` | Fragment of the current word. It can be empty. |
| first return | Candidate list |
| second return | One directive, or several directives joined with a bitwise OR |

Register the function in the command literal:

```go
cmd := &cobra.Command{
    Use:               "compare <id>",
    Args:              cobra.ExactArgs(1),
    ValidArgsFunction: completeAppConfSyncID(svc),
    RunE:              runCompare,
}
```

- Build the completer as a closure factory. Pass `svc` once and reuse the function for each command that needs it.
- Set `ValidArgsFunction` or `ValidArgs`, not both. Cobra ignores `ValidArgs` when `ValidArgsFunction` is set.
- Attach the field before `Execute()`. A function set after `Execute()` never fires.

Fixed-list completer:

```go
func completeValues(values ...string) cobra.CompletionFunc {
    return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
        var out []string
        for _, v := range values {
            if strings.HasPrefix(v, toComplete) {
                out = append(out, v)
            }
        }
        return out, cobra.ShellCompDirectiveNoFileComp
    }
}
```

Use `cobra.NoFileCompletions` for a position that must never offer files. It returns no candidates and `NoFileComp`.

### Who checks the position

- A completer attached directly to a command checks its own position, for example `if len(args) != 0 { return nil, cobra.ShellCompDirectiveNoFileComp }`.
- A completer called by a dispatcher must not check position. The dispatcher owns that check.
- A flag completer never checks position. `args` holds unrelated positional args during flag completion.

## 5. Directives

Values are bit flags. Combine them with `|`. Cobra builds the non-zero values from `1 << iota` in this order: Error, NoSpace, NoFileComp, FilterFileExt, FilterDirs, KeepOrder. `Default` is 0.

| Constant | Value | Effect |
|---|---|---|
| `ShellCompDirectiveDefault` | 0 | Let the shell add file completion |
| `ShellCompDirectiveError` | 1 | Report an error |
| `ShellCompDirectiveNoSpace` | 2 | Do not append a space after the word |
| `ShellCompDirectiveNoFileComp` | 4 | Do not add file completion |
| `ShellCompDirectiveFilterFileExt` | 8 | Candidates are extension patterns, such as `*.go`; the shell filters its file list |
| `ShellCompDirectiveFilterDirs` | 16 | Offer directories only |
| `ShellCompDirectiveKeepOrder` | 32 | Keep candidate order |

Common values:

- `4` is `NoFileComp`. This is the normal value for ID and enum lists.
- `6` is `NoSpace` plus `NoFileComp`. Use it for values that the user extends.
- `8` is `FilterFileExt` alone. Return extension patterns such as `[]string{"*.go", "*.mod"}`. Do not add `NoFileComp` to this directive.

Cobra prints the directive as `:N` in `__complete` output. Read `:4` as `NoFileComp` and `:6` as `NoSpace` plus `NoFileComp`. Many guides swap the `NoSpace` and `NoFileComp` values. Check the table above before you trust a number.

## 6. Flag values

```go
cmd.Flags().String("format", "table", "output format")
_ = cmd.RegisterFlagCompletionFunc("format", completeValues("json", "table", "csv"))
```

- Define the flag first, then register the function on the command that owns the flag.
- The call returns an error when no flag has that name. Handle the error or ignore it only when the name is certain.
- The function fires for `--format <TAB>` and for `--format=<TAB>`. In both cases `toComplete` holds the value fragment.
- `completeValues` works here because it has no position check.
- For a flag that takes a file with given extensions, `cmd.MarkFlagFilename("file", "go", "mod")` sets `FilterFileExt` for you. `cmd.MarkFlagDirname("dir")` sets `FilterDirs`.

## 7. Positional dispatch

```go
func completeResolveDifferent(svc *appconfsync.Service) cobra.CompletionFunc {
    idFn := completeAppConfSyncID(svc)
    pathFn := completeRelativePathFromCompare(svc)
    dirFn := completeDirection("use_source", "use_target")
    return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
        switch len(args) {
        case 0:
            return idFn(cmd, args, toComplete)
        case 1:
            return pathFn(cmd, args, toComplete)
        case 2:
            return dirFn(cmd, args, toComplete)
        default:
            return nil, cobra.ShellCompDirectiveNoFileComp
        }
    }
}
```

- `len(args)` is the index of the word that the user completes. `case 0` handles the first positional arg.
- Build each branch completer once, before the returned closure.
- A branch that wants file completion returns `nil, cobra.ShellCompDirectiveDefault`.
- End with `default: NoFileComp`. A fourth arg then offers nothing.

## 8. File layout

- Put all completers in one file, `completion.go`, inside the CLI package.
- Add a package comment. State which commands use default file completion and need no code.
- Write one factory per value source: service ID, enum, path from a compare result, history entry.
- Write one dispatcher per command whose positions differ in type.
- Keep command literals to one field, such as `ValidArgsFunction: completeX(svc)`.

## 9. Verification

Build the binary and call the hidden completion command. It runs the same code path as TAB.

```
go build -o /tmp/mycli ./cmd/cli
/tmp/mycli __complete compare ""
```

Output:

```
my-sync-id
another-id
:4
Completion ended with directive: ShellCompDirectiveNoFileComp
```

- Each line before `:N` is a candidate.
- `:N` is the numeric directive. `4` is `NoFileComp`.
- The last line goes to stderr. It is a debug message, not a candidate.

| Check | Command | Expected |
|---|---|---|
| First position offers values | `__complete compare ""` | candidates, `:4` |
| Prefix filter works | `__complete compare "my-"` | only `my-` matches |
| Second position uses arg one | `__complete resolve-different my-sync-id ""` | paths for that ID, `:4` |
| File position keeps file completion | `__complete save-merged id path ""` | files, `:0` |
| Extra position offers nothing | `__complete compare id extra ""` | no candidates, `:4` |
| Descriptions removed | `__completeNoDesc compare ""` | values only |
| Flag value completes | `__complete mycmd --format ""` | formats, `:4` |

Replace `mycmd` with a command that registers a flag value completer. Quote the fragment. Use `""` to test the empty fragment. A panic prints to stderr and returns no candidates. Read stderr when a position is empty.

## 10. Pitfalls

| Symptom | Cause | Fix |
|---|---|---|
| File names appear next to IDs | The directive is not `NoFileComp` | Return `NoFileComp` with candidates |
| No candidates at all | Position guard returns early, or the completer panics | Test with `__complete`, read stderr |
| Completer never fires | Function attached to the wrong command or set after `Execute()` | Attach in the command literal |
| Candidates ignore the typed prefix | No `HasPrefix` filter | Filter each candidate |
| TAB feels slow | A service call runs before the position guard | Return early, set a timeout |
| Note shows as part of the value | Missing tab, or extra spaces around the note | Use `\t` exactly, or `CompletionWithDesc` |
| Shell adds a space after a path | `NoSpace` missing | Return `NoSpace` plus `NoFileComp` |
| A tab or newline breaks the output | A raw value went into a candidate | Remove whitespace from candidate values |
| Flag completion offers nothing | Flag defined after the register call, or wrong flag name | Define the flag first, check the returned error |

## 11. Worked example

`examples/completion.go` is the full reference. It imports `connections/backend/appconfsync`, so it compiles only inside that repository. Copy the patterns and replace the service calls.

| Function | Position | Source | Directive on error |
|---|---|---|---|
| `completeAppConfSyncID` | 0 | `ListAppConfSyncs` | `Default` |
| `completeDirection` | any, via dispatcher | Fixed list | No service call |
| `completeRelativePathFromCompare` | 1 | `CompareAppConfSync` | `Default` |
| `completeRelativePathFromHistory` | 1 | `GetFilesWithHistory` | `Default` |
| `completeHistoryID` | 2 | `ListFileHistory`, with `SavedAt` as the note | `NoFileComp` |
| `completeFileContent` | 0, 1, 2 | Dispatcher: ID, compare path, `source` or `target` | per branch |
| `completeResolveDifferent` | 0, 1, 2 | Dispatcher: ID, compare path, `use_source` or `use_target` | per branch |
| `completeSaveMerged` | 0, 1, 2, 3 | Dispatcher: ID, compare path, file, `merge_to_source` or `merge_to_target` | per branch |
| `completeFileHistory` | 0, 1 | Dispatcher: ID, history path | per branch |
| `completeRevertFile` | 0, 1, 2 | Dispatcher: ID, history path, history ID | per branch |
