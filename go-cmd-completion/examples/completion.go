// Package main — shell completion helpers for connections-cli.
//
// Commands whose positional arg is a local file (contentFile) do NOT need a
// ValidArgsFunction: Cobra's default behaviour is shell file completion.
package main

import (
	"strings"
	"time"

	"connections/backend/appconfsync"

	"github.com/spf13/cobra"
)

// completeAppConfSyncID returns a ValidArgsFunction that completes appconfsync
// IDs from the service, with optional id\tname descriptions. Only position 0
// is completed; subsequent positions get NoFileComp.
func completeAppConfSyncID(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		if len(args) != 0 {
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
		objs, err := svc.ListAppConfSyncs()
		if err != nil {
			return nil, cobra.ShellCompDirectiveDefault
		}
		var completions []string
		for _, obj := range objs {
			if strings.HasPrefix(obj.ID, toComplete) {
				completions = append(completions, obj.ID)
			}
		}
		return completions, cobra.ShellCompDirectiveNoFileComp
	}
}

// completeDirection returns a ValidArgsFunction that completes from a fixed set
// of enum values, prefix-filtered against toComplete.
func completeDirection(directions ...string) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		var completions []string
		for _, d := range directions {
			if strings.HasPrefix(d, toComplete) {
				completions = append(completions, d)
			}
		}
		return completions, cobra.ShellCompDirectiveNoFileComp
	}
}

// completeRelativePathFromCompare returns a ValidArgsFunction that completes
// relative paths from the compare result for the given appconfsync ID (args[0]).
// Falls back to default file completion when the ID is not yet typed or the
// service call fails.
func completeRelativePathFromCompare(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		if len(args) < 1 {
			return nil, cobra.ShellCompDirectiveDefault
		}
		result, err := svc.CompareAppConfSync(args[0])
		if err != nil || result == nil {
			return nil, cobra.ShellCompDirectiveDefault
		}
		var completions []string
		for _, f := range result.Files {
			if strings.HasPrefix(f.RelativePath, toComplete) {
				completions = append(completions, f.RelativePath)
			}
		}
		return completions, cobra.ShellCompDirectiveNoFileComp
	}
}

// completeRelativePathFromHistory returns a ValidArgsFunction that completes
// relative paths from the set of files that have history entries for the given
// appconfsync ID (args[0]). Falls back to default file completion when the ID
// is not yet typed or the service call fails.
func completeRelativePathFromHistory(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		if len(args) < 1 {
			return nil, cobra.ShellCompDirectiveDefault
		}
		paths, err := svc.GetFilesWithHistory(args[0])
		if err != nil {
			return nil, cobra.ShellCompDirectiveDefault
		}
		var completions []string
		for _, p := range paths {
			if strings.HasPrefix(p, toComplete) {
				completions = append(completions, p)
			}
		}
		return completions, cobra.ShellCompDirectiveNoFileComp
	}
}

// completeHistoryID returns a ValidArgsFunction that completes history entry IDs
// from svc.ListFileHistory(id, relativePath). Requires at least 2 prior args
// (the appconfsync ID and relative path). Falls back to no candidates (not an
// error) when the service call fails or prior args are missing.
func completeHistoryID(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		if len(args) < 2 {
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
		entries, err := svc.ListFileHistory(args[0], args[1])
		if err != nil {
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
		var completions []string
		for _, e := range entries {
			if strings.HasPrefix(e.ID, toComplete) {
				desc := time.Unix(e.SavedAt, 0).Format(time.RFC3339)
				completions = append(completions, e.ID+"\t"+desc)
			}
		}
		return completions, cobra.ShellCompDirectiveNoFileComp
	}
}

// completeFileContent dispatches completion by arg position:
//
//	pos 0 → appconfsync ID
//	pos 1 → relative path from compare result
//	pos 2 → side enum (source | target)
func completeFileContent(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	idFn := completeAppConfSyncID(svc)
	pathFn := completeRelativePathFromCompare(svc)
	sideFn := completeDirection("source", "target")
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		switch len(args) {
		case 0:
			return idFn(cmd, args, toComplete)
		case 1:
			return pathFn(cmd, args, toComplete)
		case 2:
			return sideFn(cmd, args, toComplete)
		default:
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
	}
}

// --- positional dispatchers for multi-arg commands ---

// completeResolveDifferent dispatches completion by arg position:
//
//	pos 0 → appconfsync ID
//	pos 1 → relative path from compare result
//	pos 2 → direction enum (use_source | use_target)
func completeResolveDifferent(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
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

// completeSaveMerged dispatches completion by arg position:
//
//	pos 0 → appconfsync ID
//	pos 1 → relative path from compare result
//	pos 2 → default file completion (contentFile)
//	pos 3 → direction enum (merge_to_source | merge_to_target)
func completeSaveMerged(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	idFn := completeAppConfSyncID(svc)
	pathFn := completeRelativePathFromCompare(svc)
	dirFn := completeDirection("merge_to_source", "merge_to_target")
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		switch len(args) {
		case 0:
			return idFn(cmd, args, toComplete)
		case 1:
			return pathFn(cmd, args, toComplete)
		case 2:
			return nil, cobra.ShellCompDirectiveDefault
		case 3:
			return dirFn(cmd, args, toComplete)
		default:
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
	}
}

// completeFileHistory dispatches completion by arg position:
//
//	pos 0 → appconfsync ID
//	pos 1 → relative path from files with history
func completeFileHistory(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	idFn := completeAppConfSyncID(svc)
	pathFn := completeRelativePathFromHistory(svc)
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		switch len(args) {
		case 0:
			return idFn(cmd, args, toComplete)
		case 1:
			return pathFn(cmd, args, toComplete)
		default:
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
	}
}

// completeRevertFile dispatches completion by arg position:
//
//	pos 0 → appconfsync ID
//	pos 1 → relative path from files with history
//	pos 2 → history entry ID (with timestamp description)
func completeRevertFile(svc *appconfsync.Service) func(*cobra.Command, []string, string) ([]string, cobra.ShellCompDirective) {
	idFn := completeAppConfSyncID(svc)
	pathFn := completeRelativePathFromHistory(svc)
	histFn := completeHistoryID(svc)
	return func(cmd *cobra.Command, args []string, toComplete string) ([]string, cobra.ShellCompDirective) {
		switch len(args) {
		case 0:
			return idFn(cmd, args, toComplete)
		case 1:
			return pathFn(cmd, args, toComplete)
		case 2:
			return histFn(cmd, args, toComplete)
		default:
			return nil, cobra.ShellCompDirectiveNoFileComp
		}
	}
}
