---
name: agents-md-generator
description: Generates or updates AGENTS.md documentation files in repository root directories and all submodule directories, following existing project conventions, structure, rules, and historical patterns from the current codebase. Use when you need to create, refresh, or add AGENTS.md documentation to a multi-module project.
---

# AGENTS.md Generator

## Overview
Generates or updates AGENTS.md documentation for multi-module repositories — at the root and in every relevant submodule — following the project's existing conventions, structure, rules, and documentation patterns.

## When NOT to Use

- Single-file repos or repos with no submodule structure (a root AGENTS.md alone suffices).
- Repos with hand-curated AGENTS.md files that intentionally diverge from a generated convention.
- Repos where AGENTS.md is maintained by another tool or CI process.

## Workflow

### Step 1: Discover Repository Context
1. Identify the repository root directory from the current working directory or user input.
2. Find all logical submodule directories that should have AGENTS.md files (typically all top-level and nested directories that contain standalone packages or functional modules).
3. Inspect any existing AGENTS.md files in the repository to capture existing patterns, heading hierarchy, formatting conventions, and core rules.
4. Collect project-wide development and operation rules from existing documentation.

### Step 2: Collect Module-Specific Information
For each directory (root and each submodule):
1. Infer the primary responsibility of the module from its code, filename conventions, and existing comments.
2. Identify key sub-packages, core components, and public interfaces.
3. Extract any module-specific configuration requirements, environment variables, or development rules.
4. Record the canonical relative path of the module.

### Step 3: Generate or Update AGENTS.md
Follow the existing structure detected in the repository:
- **Root AGENTS.md**: Include global system architecture overview, sub-module architecture guide (each module with responsibility and path), and core development/operation rules.
- **Sub-module AGENTS.md**: Include module-specific responsibility, detailed architecture breakdown, module-specific rules, and development guidelines relevant to working in that module.

Maintain consistency with:
- Existing heading hierarchy and section naming
- Same formatting conventions (lists, code blocks, tables)
- Concise token-efficient content (only include information that helps an agent work in the repository)
- Clear separation between root-level high-level info and submodule-level detailed info

### Step 4: Validate
1. Verify that all required sections are present in each AGENTS.md.
2. Check that paths and responsibility descriptions match the actual codebase structure.
3. Ensure no critical rules from existing documentation are omitted.
4. Confirm consistency in formatting and structure across all generated/updated files.

## Examples
See the following reference examples from an existing production repository:
- [Root AGENTS.md example](references/example-orcaagents-root.md)
- [Submodule AGENTS.md example](references/example-submodule-agents.md)
