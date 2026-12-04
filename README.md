# W3C Community Group activity

Two charts of how busy the [W3C Community Groups](https://www.w3.org/community/groups/) are. A *message* is a post on the group's public mailing list, or on GitHub an issue or pull request opened or a comment (by a person, not a bot), over the last 105 days, alongside the group's participant count.

* `index.html` has two bar charts. The first is messages per group, busiest first, with a colour for each kind: mailing list, GitHub issues and PRs opened, and GitHub comments. The second is participants: each bar is the number of people signed up to the group, coloured by where those who posted did so (the list, opening a GitHub issue or PR, or only commenting), and the grey remainder is the inactive participants. It can be sorted by total participants or by active ones.
* `treemap.html` is a treemap of groups clustered by topic, sized by messages, participants or *active participants* (there's a toggle); hover for the breakdown.

In both, a group's name links to its page on w3.org. Hovering shows each kind's count and how many different people posted it.

*Active participants* are the people who posted: the distinct list authors plus the distinct GitHub people. A mailing list name can't be matched to a GitHub login, so someone active in both places counts twice; read it as an upper bound. On the list they're the distinct names on the archive's by-author pages, so someone who posts under two names is counted twice. On GitHub they're distinct logins.

The mailing list archive only gives monthly totals, so the list's window is whole months and approximate (September to the current month, when run in early December). GitHub's counts are exact to the day.

The site is static and served from the `gh-pages` branch. The charts read `data.json`, so refreshing the data is all it takes to update them.

## How it works

`cg.rb` scrapes the Community Group index for each group's name, home page, id and participant count. It then reads the group's archive at `lists.w3.org/Archives/Public/public-<id>/` and adds up the monthly message counts that fall inside the window. Groups get a topic *cluster* (semantic Web, a11y, XML and so on) by matching regular expressions against their names; anything that doesn't match is left unclustered, and the treemap shows those as `none`.

Two things in `cg.rb` need occasional hand-editing:

* The `case` in `cluster_for` that assigns clusters. The first matching pattern wins, so new kinds of group stay unclustered until someone adds a pattern. After editing it, `make recluster` reassigns the clusters in `data.json` without contacting w3.org.
* `LIST_NAMES`, for the few groups whose list isn't called `public-<id>`. `socialcg` uses `public-socialweb`, for example.

### GitHub

Most groups now work on GitHub. Each group's home page can declare a "GitHub repositories" link, and `cg.rb` records it as `github_link` (142 of 196 groups did when I checked). It's either a single repository or a whole organisation. Links that only appear in a group's page text aren't used, because many point at other projects' issues rather than the group's own repositories.

With `GITHUB_TOKEN` set, it also adds two things from the GitHub API, for a repository or summed over an organisation's non-fork repositories (the first 300):

* `github_stats`: stars, forks, open issues and the last push time, plus the name of the most recently pushed repository.
* `github_activity`: issues and pull requests opened (`opened`), and comments on them including review comments (`comments`), since the start of the same 105-day window, with the number of distinct people behind each (`openers`, `commenters`) and in all (`people`, since someone can do both). These are the GitHub counterpart of mailing list messages, so the charts count them as messages. Bots are left out. In an organisation, archived repositories and ones with no issues, no push in the window and nothing open are skipped. If a repository has more than 1,000 items of one kind, the count is cut short and `truncated` is set. Without a token only the links are gathered; the API allows 60 requests an hour unauthenticated, which isn't enough for ~200 groups. A token needs no scopes, since it only reads public data. The script never prints it.

`make github` refreshes just the GitHub fields in `data.json`, without rescraping the mailing lists.

The script is based on [Sam Ruby's original](https://gist.github.com/rubys/81f7246ff5e96b504643).

## Usage

You need Ruby and the `nokogiri` gem.

```
make deps     # gem install nokogiri
make update   # regather data.json from w3.org (and GitHub, if GITHUB_TOKEN is set)
make serve    # serve the charts at http://localhost:8000/
```

`make update` takes a few minutes; it makes several requests per group to w3.org (its mailing list, one author page per month, and its home page; about 1,200 in all) and waits between them, so expect it to take 10 to 15 minutes, longer with a token because of the GitHub calls. It writes to a temporary file first and only replaces `data.json` if the result looks sane: at least one group, and no more than 5% of mailing lists unreadable. A failed run leaves the old data in place. Commit the new `data.json` to publish it.

w3.org rate-limits scripted clients with `429 Too Many Requests`. The script waits between requests and, when it gets a 429, backs off for the time given in `Retry-After` (or an increasing delay if there isn't one). If a run still fails, wait a while and try again rather than looping on it.

`make serve` is needed because the charts load `data.json` with an XHR, which browsers won't do from a `file:` URL.
