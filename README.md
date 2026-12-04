# W3C Community Group activity

Two charts of how busy the [W3C Community Groups](https://www.w3.org/community/groups/) are. Activity here means public mailing list traffic: the number of messages each group's list received over the last 105 days (roughly three months), alongside the group's participant count.

* `index.html` is a bar chart of messages per group, busiest first.
* `treemap.html` is a treemap of groups clustered by topic, sized by messages or participants (there's a toggle).

The site is static and served from the `gh-pages` branch. The charts read `data.json`, so refreshing the data is all it takes to update them.

## How it works

`cg.rb` scrapes the Community Group index for each group's name, home page, id and participant count. It then reads the group's archive at `lists.w3.org/Archives/Public/public-<id>/` and adds up the monthly message counts that fall inside the window. Groups get a topic *cluster* (semantic Web, a11y, XML and so on) by matching regular expressions against their names; anything that doesn't match is left unclustered, and the treemap shows those as `none`.

Two things in `cg.rb` need occasional hand-editing:

* The `case` in `cluster_for` that assigns clusters. The first matching pattern wins, so new kinds of group stay unclustered until someone adds a pattern. After editing it, `make recluster` reassigns the clusters in `data.json` without contacting w3.org.
* `LIST_NAMES`, for the few groups whose list isn't called `public-<id>`. `socialcg` uses `public-socialweb`, for example.

The script is based on [Sam Ruby's original](https://gist.github.com/rubys/81f7246ff5e96b504643). The GitHub statistics code in it (`fetch_github_link`, `fetch_github_stats`) is currently switched off.

## Usage

You need Ruby and the `nokogiri` gem.

```
make deps     # gem install nokogiri
make update   # regather data.json from w3.org
make serve    # serve the charts at http://localhost:8000/
```

`make update` takes a few minutes; it makes one request per group (about 200) and waits between them. It writes to a temporary file first and only replaces `data.json` if the result looks sane: at least one group, and no more than 5% of mailing lists unreadable. A failed run leaves the old data in place. Commit the new `data.json` to publish it.

w3.org rate-limits scripted clients with `429 Too Many Requests`. The script waits between requests and, when it gets a 429, backs off for the time given in `Retry-After` (or an increasing delay if there isn't one). If a run still fails, wait a while and try again rather than looping on it.

`make serve` is needed because the charts load `data.json` with an XHR, which browsers won't do from a `file:` URL.
