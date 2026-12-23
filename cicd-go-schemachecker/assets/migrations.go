// Package migrations embeds the Atlas versioned migration files.
// Callers pass FS to the migration runner (e.g. postgres.OpenPool).
//
// The directory must stay flat: Atlas and the //go:embed pattern operate on
// top-level *.sql files only. Use the `.seed.sql` suffix convention for seed
// data instead of subdirectories.
package migrations

import "embed"

//go:embed *.sql atlas.sum
var FS embed.FS
