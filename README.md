# cramerDBlite

**cramerdb** is an R package for interacting with the CramerDB API. It provides simple functions to explore endpoints, fetch data into data frames, and push data back to the database.

**cramerDBlite** is a modified version of the `cramerdb` package. The modifications focused on:

- minimal dependencies
- simplified code and decreased code complexity
- additional tests
- security improvements
- decreased verbosity

The `cramerDBlite` package is roughly 1/3 the amount of code while preserving essential functionality.

## Installation

```r

# Install cramerdb from GitHub
pak::pak("mattespe/CramerDb_R@lite")

# Load the package
library(cramerDBlite)
```

## Quick Start

```r
# 1. Set your authentication token (see Authentication section)

# 2. Explore available endpoints
endpoints()

endpoints("seine")

# 3. Fetch data
seine_events <- fetch("seine/event/")

seine_hauls <- fetch("seine/haul/")

# 5. Push data back
create("seine/event/", new_events)

update("seine/event/", updated_events)
upsert("seine/event/", new_or_updated_events)
```

---

## Authentication

### Set Your Token

Get your API token from the CramerDB web interface (https://internal.cramerdb.com/account).

`set_token()` is disabled and stops with an error if you call it. It used to print the token to the console and record it in `.Rhistory`, which is often saved or shared accidentally.

Store the token outside your session history using one of these methods instead:

**Option 1 — R option in `~/.Rprofile`:**
```r
options(cramerdb.token = "your-api-token")
```

**Option 2 — Environment variable in `~/.Renviron`:**
```
CRAMERDB_TOKEN=your-api-token
```

Either file should be readable only by you:
```r
Sys.chmod("~/.Rprofile", mode = "0400")
```

Keep these files private — do not share or commit them.

### Connection Testing

Verify authentication:

```r
whoami()
```

### Retrieve Your Token

`get_token()` is disabled and stops with an error if you call it.
Returning the token lets it be printed to the console, which risks the
same `.Rhistory`/log leak as `set_token()`.

To confirm a token is configured and accepted, use `whoami()` (see
Connection Testing above). If you need the raw value, read it directly:

```r
getOption("cramerdb.token")
Sys.getenv("CRAMERDB_TOKEN")
```

---

## Exploring Endpoints

### List Available Endpoints

The `endpoints()` function helps you navigate the API structure:

```r
# List top-level endpoints
endpoints()
# Available endpoints at https://cramerdb.com/api/:
#   biology              https://cramerdb.com/api/biology/
#   core                 https://cramerdb.com/api/core/
#   habitatbreak         https://cramerdb.com/api/habitatbreak/
#   lab                  https://cramerdb.com/api/lab/
#   logger               https://cramerdb.com/api/logger/
#   permitting           https://cramerdb.com/api/permitting/
#   seine                https://cramerdb.com/api/seine/
#   snorkel              https://cramerdb.com/api/snorkel/
#   stranding            https://cramerdb.com/api/stranding/
#   tagging              https://cramerdb.com/api/tagging/
#   veg-rec              https://cramerdb.com/api/veg-rec/

# Drill down into specific sections
endpoints("seine")
# Available endpoints at https://cramerdb.com/api/seine/:
#   event                https://cramerdb.com/api/seine/event/
#   haul                 https://cramerdb.com/api/seine/haul/
#   net                  https://cramerdb.com/api/seine/net/
#   sample               https://cramerdb.com/api/seine/sample/

endpoints("biology")
endpoints("lab")
```

### Discover Fields

Use `fields()` to see what columns an endpoint returns:

```r
fields("seine/event/")
# Fields at https://cramerdb.com/api/seine/event/:
#   id                        string
#   project                   field (required)
#   survey                    field (required)
#   subsite                   field
#   event_date                date (required)
#   ...
```

### Look Up Coded Values

Many fields store a code instead of text (e.g. `size_class = 3`). The
`choices()` function shows what each code means. It returns the lookup table
invisibly, so you can save it and join it to fetched data:

```r
choices("macro/macroinvertebrates/")
# Choices at https://cramerdb.com/api/macro/macroinvertebrates/
# size_class
#   1  Small
#   2  Large

sizes <- choices("macro/macroinvertebrates/", field = "size_class")
```

The API only provides this information to accounts with write access to the
endpoint. For other accounts, `choices()` prints a note and returns `NULL`.

---

## Fetching Data (Pull)

The `fetch()` function retrieves data from the API and converts it into an R data frame.

### Basic Fetch

Use relative paths (automatically prepends `https://cramerdb.com/api/`):

```r
# Fetch seine events
events <- fetch("seine/event/")

# Fetch seine hauls
hauls <- fetch("seine/haul/")

# Fetch biology data
fish <- fetch("biology/fish/")

# Fetch lab samples
samples <- fetch("lab/sample/")
```

### Fetch with Full URLs

You can still use full URLs if needed:

```r
events <- fetch("https://cramerdb.com/api/seine/event/")
```

### Spatial Data (GeoJSON)

For an endpoint that returns GeoJSON, `fetch()` returns a plain data frame.
Each feature's properties become columns, and its id becomes the `id` column.
The geometry is not returned.

```r
sites <- fetch("core/site/")
```

### Nested Fields

Most fields hold a single value and become ordinary columns. A missing or null
value becomes `NA`. Some fields hold an array or an object (e.g. a list of
related ids). These become list-columns (i.e. columns whose cells can each
hold a vector or list). Each cell holds the value as the API sent it:

```r
df <- fetch("lab/scales/")
names(Filter(is.list, df))   # which columns are list-columns
```

### Raw Values vs. Labels

By default the `fetch()` function returns each value as it is stored. A related
record such as `species` comes back as its UUID, which you can join to
`fetch("core/species/")`. A coded field comes back as its code. The `choices()`
function shows what each code means. Set `labels = TRUE` to get readable labels
instead:

```r
fish <- fetch("snorkel/fish/")                 # species = "4be92a7b-..."
fish <- fetch("snorkel/fish/", labels = TRUE)  # species = "California Roach"
```

Stored values are what `update()` and `upsert()` expect, so fetch without
labels when you plan to edit and send records back.

### Pagination

The `fetch()` function automatically handles pagination, fetching all pages and combining them into a single data frame:

```r
# Fetches all pages automatically
all_events <- fetch("seine/event/")
```

---

## Pushing Data (Create/Update)

### Create New Records

Use `create()` to add new records via POST:

```r
# Create a data frame with new records
new_events <- data.frame(
  event_date = c("2025-01-15", "2025-01-16"),
  location = c("Site A", "Site B"),
  notes = c("Morning survey", "Evening survey")
)

# Push to the API
create("seine/event/", new_events)
```

### Update Existing Records

Use `update()` to modify existing records via PATCH. Requires an `id` column:

```r
# Fetch existing data
events <- fetch("seine/event/")

# Modify some records
events$notes[1] <- "Updated notes"

# Push updates back
update("seine/event/", events)
```

### Upsert (Create or Update)

Use `upsert()` to update records if they exist (based on `id`), or create them if they don't:

```r
# Mix of existing and new records
mixed_events <- data.frame(
  id = c(1, 2, NA, NA),  # IDs 1,2 exist; NA will create new
  event_date = c("2025-01-15", "2025-01-16", "2025-01-17", "2025-01-18"),
  notes = c("Updated", "Updated", "New", "New")
)

# Updates records 1 & 2, creates two new records
upsert("seine/event/", mixed_events)
```

One caution applies when you supply an `id`. The API answers "no such
record" and "that record is not yours to see" with the same response. A
record you lack permission on therefore looks exactly like a record that
does not exist. The `upsert()` function creates it, which duplicates the
original instead of updating it. It warns whenever this happens and lists
the ids involved. To stop on them instead:

```r
upsert("seine/event/", mixed_events, on_missing = "error")
```

### Rows the Server Rejects

By default, a row the server rejects stops the whole push. The rows after
it are never sent. That is the safe choice when a rejection means
something is wrong with the batch as a whole.

On a long push you may prefer to get the good rows in and sort out the bad
ones afterward. Set `on_error = "continue"`:

```r
create("seine/event/", new_events, on_error = "continue")
```

The push then runs to the end. Rejected rows are skipped, and a warning
lists their row numbers along with what the server said about each. The
return value is `FALSE` if any row failed and `TRUE` otherwise. A script
can check it:

```r
ok <- create("seine/event/", new_events, on_error = "continue")
if (!ok) stop("some rows were rejected")
```

The `update()` and `upsert()` functions take the same argument.

### Spatial Data (GeoJSON)

For endpoints that accept GeoJSON, pass an `sf` object and it will automatically format as GeoJSON Features:

```r
library(sf)

# Create spatial data
sites <- st_as_sf(
  data.frame(
    name = c("Site A", "Site B"),
    lon = c(-121.5, -121.6),
    lat = c(38.5, 38.6)
  ),
  coords = c("lon", "lat"),
  crs = 4326
)

# Push spatial data
create("core/site/", sites)
```

Only POINT geometries can be sent. Any other geometry type (e.g. a polygon)
stops with an error before anything is sent. Use `sf::st_drop_geometry()` to
send the attributes alone. A row with an empty geometry is sent with a null
geometry.

---

## Advanced Features

### Dry-Run Mode

Preview what would be sent before actually sending it:

```r
# See what would be created without actually sending
create("seine/event/", new_events, dry_run = TRUE)

# Works with update() and upsert() too
update("seine/event/", events, dry_run = TRUE)
upsert("seine/event/", events, dry_run = TRUE)
```

### Verbose/Quiet Control

Control output verbosity for scripts vs interactive use:

```r
# Suppress all progress/styling (useful for scripts)
options(cramerdb.verbose = FALSE)
fetch("seine/event/")  # Silent operation

# Enable verbose output
options(cramerdb.verbose = TRUE)
fetch("seine/event/")  # Shows progress bars and messages

# Default: quiet 
```

---

## Advanced Options

### Custom Base URL

If you need to use a different API base URL:

```r
fetch("seine/event/", base_url = "https://staging.cramerdb.com/rest/")
create("seine/event/", data, base_url = "https://staging.cramerdb.com/rest/")
```

Every request is checked before the token is attached, so a stray URL cannot
carry your API key to somebody else's server. Two things must hold. First,
the address must use `https`. Second, its host must be on the allowed list,
which starts out holding `cramerdb.com` and `api.cramerdb.com`. A base URL
on any other host needs that host added first, as shown below.

The check covers the address you pass in. It also covers every page of a
paginated result, including the follow-on links the server itself supplies.
Redirects are not followed at all, since the destination cannot be checked
before the request goes out.

To reach another CramerDB deployment, add its hostname:

```r
options(cramerdb.allowed_hosts = "cramerdb.example.org")
```

Give a bare hostname here, not a full URL. Add only hosts you trust. The
package will send your token to anything on this list.

### Custom ID Column

By default, CRUD operations use the `id` column. To use a different column:

```r
update("seine/event/", events, id_col = "event_id")
upsert("seine/event/", events, id_col = "event_id")
```

### Manual Headers

Override the stored token with custom headers:

```r
custom_headers <- list(Authorization = "Token different_token_here")
fetch("seine/event/", headers = custom_headers)
create("seine/event/", data, headers = custom_headers)
```

### Chunk Size for Batch Operations

Control how many records are sent per batch (default: 200):

```r
# Send 50 records at a time
create("seine/event/", large_dataset, chunk_size = 50)
```

---

## Complete Workflow Example

```r
library(cramerdb)

# 1. Authenticate
whoami()

# 2. Explore the API
endpoints()
endpoints("seine")

# 3. Discover fields for an endpoint
fields("seine/event/")

# 4. Fetch existing data (optionally filtered)
seine_events <- fetch("seine/event/")
seine_events_hw <- fetch("seine/event/", query = list(project = "Hallwood"))
seine_hauls <- fetch("seine/haul/")

# 5. Analyze/modify data
seine_events <- seine_events |>
  filter(event_date > "2024-01-01") |>
  mutate(notes = paste(notes, "- Reviewed"))

# 6. Update records
update("seine/event/", seine_events)

# 7. Create new records
new_hauls <- data.frame(
  event_id = 123,
  haul_number = c(1, 2, 3),
  start_time = c("08:00", "10:00", "12:00")
)

create("seine/haul/", new_hauls)

# 8. Verify changes
updated_events <- fetch("seine/event/")
```

---

## Function Reference

### Core Functions

| Function | Description |
|----------|-------------|
| `fetch(url)` | Fetch data into a data frame |
| `create(url, data)` | Create new records (POST) |
| `update(url, data)` | Update existing records (PATCH) |
| `upsert(url, data)` | Create or update records |

### Authentication

| Function | Description |
|----------|-------------|
| `set_token(token)` | Disabled; errors with setup instructions |
| `get_token()` | Disabled; errors with setup instructions |
| `clear_token()` | Remove token from current session (option and env var) |
| `whoami()` | Check authentication status |

### Discovery & Navigation

| Function | Description |
|----------|-------------|
| `endpoints(path)` | List available API endpoints |
| `fields(path)` | List field names at an endpoint |
| `choices(path)` | List what each code means for choice fields |


---

## Troubleshooting

### "Unexpected content type text/html"

This error occurs when not authenticated. Make sure to:
1. Set your token (see the Authentication section)
2. Verify authentication: `whoami()`

### "Failed to parse URL: Bad scheme"

Make sure to reload the package after installation:
```r
devtools::load_all()  # if developing
# or
library(cramerDBlite)  # after restarting R
```

### "HTTP 401 Unauthorized"

Your token may be invalid or expired. Get a new token from the CramerDB web interface (see the Authentication section for how to store it).

---

## LLM Policy

This project is developed with assistance from AI coding agents,
including Claude Code. Agent-assisted contributions are accepted subject
to the following. A change not meeting these requirements will not be
merged.

1. Style and idioms MUST match the project's existing code. This
   includes avoiding new dependency debt and favoring ease of
   maintenance over cleverness.
2. New functionality MUST be tested using the existing test suite's
   conventions.
3. New functionality or any change in behavior MUST be documented
   following the project's existing documentation style.
4. Changes MUST be intentional and motivated by a real defect or a
   required piece of functionality — not spontaneous refactors,
   speculative features, or unrequested abstractions. Where the project
   exposes a stable interface (e.g. an R package's exported functions),
   existing behavior MUST NOT break unless it can be demonstrated to be
   erroneous.
5. Every commit containing agent-assisted work MUST carry an
   `Assisted-by:` trailer naming the agent, model version, and any
   additional tooling used, e.g. `Assisted-by: Claude:Sonnet-5
   Claude-Code`. Basic development tools (git, gcc, make, editors)
   should not be listed.
6. All agent-assisted contributions MUST be reviewed and signed off by a
   human before inclusion. The human reviewer is ultimately responsible
   for any resulting errors or bugs.

Agents should read the project's `CLAUDE.md`, where present, since it is
curated to inform the points above with project-specific detail.
