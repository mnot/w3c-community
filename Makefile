RUBY ?= ruby
PORT ?= 8000

.PHONY: help
help:
	@echo "make deps    install the Ruby gem the scraper needs"
	@echo "make update  re-gather data.json from w3.org (takes a few minutes)"
	@echo "make github  refresh only the GitHub links and stats (stats need GITHUB_TOKEN)"
	@echo "make recluster reassign clusters in data.json after editing cg.rb (offline)"
	@echo "make serve  serve the charts at http://localhost:$(PORT)/"

.PHONY: deps
deps:
	gem install nokogiri

# Write to a temporary file and sanity-check it, so a bad run (no groups, or
# many mailing lists that couldn't be read) leaves data.json untouched.
.PHONY: update
update:
	$(RUBY) cg.rb > data.json.tmp
	$(RUBY) -Eutf-8 -rjson -e 'r = JSON.parse(File.read("data.json.tmp"))["results"].values; \
	  abort "no groups found" if r.empty?; \
	  abort "no participant counts; the page markup has probably changed" if r.none? { |g| g["participants"] > 0 }; \
	  bad = r.count { |g| g["messages"].nil? || g["list_authors"].nil? }; \
	  abort "#{bad} of #{r.size} mailing lists failed; keeping old data.json" if bad > r.size / 20'
	mv data.json.tmp data.json

# Refresh only the GitHub fields. Set GITHUB_TOKEN to include repository
# stats; without it only the links are gathered.
.PHONY: github
github:
	$(RUBY) cg.rb --github data.json > data.json.tmp
	mv data.json.tmp data.json

# After editing the cluster patterns in cg.rb; doesn't contact w3.org.
.PHONY: recluster
recluster:
	$(RUBY) cg.rb --recluster data.json > data.json.tmp
	mv data.json.tmp data.json

.PHONY: serve
serve:
	python3 -m http.server $(PORT)

.PHONY: clean
clean:
	rm -f data.json.tmp
