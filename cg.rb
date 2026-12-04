
# based on Sam Ruby's https://gist.github.com/rubys/81f7246ff5e96b504643

require 'open-uri'
require 'nokogiri'
require 'date'
require 'json'
require 'set'
require 'uri'
require 'net/http'

Encoding.default_external = Encoding::UTF_8

# w3.org rate-limits (429); pace requests and back off when it pushes back.
REQUEST_DELAY = 0.5
MAX_ATTEMPTS = 6

def get_html(uri)
  attempt = 0
  begin
    sleep REQUEST_DELAY
    Nokogiri::HTML5(URI.parse(uri.to_s).open('User-Agent' => 'cg-stats').read)
  rescue OpenURI::HTTPError => e
    attempt += 1
    raise unless e.io.status[0] == '429' && attempt < MAX_ATTEMPTS
    wait = (e.io.meta['retry-after'] || (2**attempt * 5)).to_i
    warn "Rate limited; waiting #{wait}s"
    sleep wait
    retry
  end
end

def main(lookback)

  results = {}
  index = URI.parse('https://www.w3.org/community/groups/')
  groups_page = get_html(index)
  groups_page.css('.maincolumn .cg').each do |group_div|
    group = {}
    group['name'] = group_div.css(".group-title")[0].text.strip
    # The count is only text now: "(1757 participants)"
    participants_str = group_div.css(".group-meta .participants")[0].text[/[\d,]+/]
    group['participants'] = participants_str.to_s.delete(',').to_i
    group['home'] = index + group_div.css(".group-title a")[0]['href']
    group['id'] = group_div.css(".group-title a")[0]['id'].sub(/^#/, '')
    list = fetch_list_messages(group['id'], lookback)
    group['messages'] = list[:messages]
    group['list_authors'] = list[:authors]

    group['cluster'] = cluster_for(group['name'])
    results[group['id']] = group
  end
  add_github(results, lookback)

  data = {
    'date_gathered' => Date.today,
    'results' => results
  }
  return JSON.pretty_generate(data)
end

# First matching pattern wins, so earlier clusters take precedence.
def cluster_for(name)
  case name
    when /semantic/i then 'semantic Web'
    when /rdf/i then 'semantic Web'
    when /ontology/i then 'semantic Web'
    when /schema/i then 'semantic Web'
    when /accessible/i then 'a11y'
    when /accessibility/i then 'a11y'
    when /wcag/i then 'a11y'
    when /linked/i then 'semantic Web'
    when /owl/i then 'semantic Web'
    when /browser/i then 'browser'
    when /html/i then 'HTML'
    when /hypertext/i then 'HTML'
    when /xml/i then 'XML'
    when /xforms/i then 'XML'
    when /xpath/i then 'XML'
    when /mobile/i then 'mobile'
    when /open data/i then 'open data'
    when /w3c/i then 'W3C'
    when /process/i then 'process'
    when /voting/i then 'process'
    when /hydra/i then 'semantic Web'
    when /sparql/i then 'semantic Web'
    when /svg/i then 'SVG'
    when /gov/i then 'egov'
    when /media/i then 'media'
    when /audio/i then 'media'
    when /video/i then 'media'
    when /payment/i then 'payments'
    when /\bact rules\b/i, /\baria\b/i, /captions/i, /adaptation/i then 'a11y'
    when /\bai\b/i, /agent/i, /artificial intelligence/i, /machine learning/i,
         /cognitive/i, /nlweb/i, /generative/i, /typed context/i then 'AI'
    when /credential/i, /identity/i, /\bdid\b/i, /passkey/i, /verifiable/i,
         /wallet/i, /authenticity/i, /credible/i then 'identity'
    when /vocabular/i, /ontolog/i, /\bshex\b/i, /shape expressions/i, /notation 3/i,
         /odrl/i, /reconciliation/i, /fa[cç]ades/i, /holon/i then 'semantic Web'
    when /privacy/i, /security/i, /threat/i, /safety/i, /fraud/i, /forensics/i,
         /ethtrust/i, /\bswag\b/i then 'security & privacy'
    when /advertising/i then 'advertising'
    when /web of things/i, /web thing/i, /bluetooth/i, /\bnfc\b/i, /device/i,
         /smart city/i then 'IoT & devices'
    when /immersive/i, /metaverse/i, /games/i, /gaming/i, /avatar/i then 'XR & games'
    when /xproc/i, /xslt/i, /xquery/i, /markup/i then 'XML'
    when /publishing/i, /portable web/i then 'publishing'
    when /music/i, /voice/i then 'media'
    when /solid/i, /nostr/i, /unhosted/i, /social/i, /decentral/i then 'decentralised web'
    when /\bdata\b/i, /dataspace/i, /openactive/i, /tdm/i then 'open data'
    when /equity/i, /civic/i, /ethical/i, /positive work/i, /sustainab/i, /biomass/i,
         /circular economy/i, /supply chain/i, /care model/i then 'society'
    when /community group/i, /spec editors/i, /^documentation$/i then 'process'
    when /webassembly/i, /webextensions/i, /webview/i, /web components/i,
         /web editing/i, /web frameworks/i, /platform incubator/i, /webdx/i,
         /\bcss/i, /open ui/i, /\bgpu\b/i, /autofill/i, /screen capture/i,
         /second screen/i, /\brum\b/i, /performance/i, /canvas/i, /design/i,
         /miniapps/i, /embedded web/i, /\bapi\b/i, /sync on the web/i,
         /no build/i, /information architecture/i, /layer/i then 'web platform'
  end
end

# CGs whose mailing list name differs from their id
LIST_NAMES = { 'socialcg' => 'socialweb' }

# Messages in the whole months after +start+, and how many distinct people
# posted them (nil if the list can't be read). People are counted from the
# archive's by-author pages, which group by display name, so someone posting
# under two names counts twice.
def fetch_list_messages(id, start)
  list = "https://lists.w3.org/Archives/Public/public-#{LIST_NAMES.fetch(id, id)}/"
  messages = 0
  months = []
  begin
    list_doc = get_html(list)
    list_doc.search('tbody tr').each do |tr|
      next if tr.at('td').text == 'n/a'
      date=Date.parse(tr.at('td').text)
      next unless date > start
      count = tr.search('td').last.text.to_i
      messages += count
      months << tr.at('td a')['href'] if count > 0
    end
  rescue
    warn "Problem checking mailing list for #{id}"
    return { messages: nil, authors: nil }
  end

  authors = Set.new
  begin
    months.each do |month|
      names = get_html(URI.join(list, month, 'author.html')).css('main h2.heading')
      # The archive's own pages can disagree (a month counted in the index
      # but empty by author); that's unknown, not zero.
      raise "no authors listed for #{month}" if names.empty?
      names.each { |h| authors << h.text.strip.downcase.gsub(/\s+/, ' ') }
    end
  rescue => e
    warn "Problem reading authors on the mailing list for #{id}: #{e.message}"
    return { messages: messages, authors: nil }
  end
  { messages: messages, authors: authors.size }
end

# The repository a group declares on its home page (the "GitHub repositories"
# link), or nil. Links in the page text aren't used; many are references to
# other projects' issues.
def fetch_github_link(cg_home)
  doc = get_html(cg_home)
  href = doc.css('a.repo').map { |a| a['href'] }.find { |h| h =~ %r{\Ahttps?://github\.com/[^/]+}i }
  href&.sub(%r{/+\z}, '')
rescue StandardError
  warn "Problem checking home page <#{cg_home}>"
  nil
end

# GitHub's API allows 60 requests an hour without a token and 5,000 with one,
# so stats are only gathered when GITHUB_TOKEN is set.
GITHUB_ORG_PAGES = 3 # of 100 repos each

def github_api(path, redirects = 3)
  return nil if $github_limited
  uri = URI("https://api.github.com/#{path}")
  req = Net::HTTP::Get.new(uri)
  req['User-Agent'] = 'cg-stats'
  req['Accept'] = 'application/vnd.github+json'
  req['Authorization'] = "Bearer #{ENV['GITHUB_TOKEN']}"
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
  case res.code
  when '200'
    JSON.parse(res.body)
  when '301', '302', '307'
    # renamed or moved repository
    return nil if redirects <= 0
    github_api(URI(res['location']).request_uri.sub(%r{\A/}, ''), redirects - 1)
  when '403', '429'
    warn "GitHub API refused #{path} (#{res.code}); skipping the rest of the GitHub stats"
    $github_limited = true
    nil
  else
    warn "GitHub API #{res.code} for #{path}"
    nil
  end
rescue StandardError => e
  warn "Problem with GitHub API request for #{path}: #{e.class}"
  nil
end

def repo_stats(repo)
  {
    'stargazers' => repo['stargazers_count'].to_i,
    'forks' => repo['forks_count'].to_i,
    'open_issues' => repo['open_issues_count'].to_i,
    'pushed_at' => repo['pushed_at']
  }
end

# The repositories behind a link: the one repository, or an organisation's
# (or user's) non-fork repositories. Returns [repos, is_org].
def github_repos(github_link)
  owner, name = URI.parse(github_link).path.split('/').reject(&:empty?)
  return [nil, false] unless owner

  if name
    repo = github_api("repos/#{owner}/#{name}")
    return [repo.is_a?(Hash) ? [repo] : nil, false]
  end

  repos = []
  GITHUB_ORG_PAGES.times do |i|
    page = github_api("orgs/#{owner}/repos?per_page=100&page=#{i + 1}") ||
           github_api("users/#{owner}/repos?per_page=100&page=#{i + 1}")
    break unless page.is_a?(Array)
    repos.concat(page)
    break if page.size < 100
  end
  repos.reject! { |r| r['fork'] }
  [repos.empty? ? nil : repos, true]
end

# Stars, forks and so on for a repository, or summed over an organisation's
# repositories; 'repo_name' is the most recently pushed one.
def github_stats(repos, is_org)
  unless is_org
    repo = repos.first
    return repo_stats(repo).merge('repo_name' => repo['full_name'],
                                  'subscribers' => repo['subscribers_count'].to_i)
  end
  latest = repos.max_by { |r| r['pushed_at'].to_s }
  {
    'repo_name' => latest['full_name'],
    'repos' => repos.size,
    'stargazers' => repos.sum { |r| r['stargazers_count'].to_i },
    'forks' => repos.sum { |r| r['forks_count'].to_i },
    'open_issues' => repos.sum { |r| r['open_issues_count'].to_i },
    'pushed_at' => latest['pushed_at']
  }
end

GITHUB_LISTING_PAGES = 10 # of 100 items each

# All items of a paginated list: [items, truncated]
def github_listing(path)
  items = []
  GITHUB_LISTING_PAGES.times do |i|
    page = github_api("#{path}#{path.include?('?') ? '&' : '?'}per_page=100&page=#{i + 1}")
    return [items, false] unless page.is_a?(Array)
    items.concat(page)
    return [items, false] if page.size < 100
  end
  [items, true]
end

# Posts by people since a date, the GitHub counterpart of list messages:
# issues and pull requests opened, and comments on them (including review
# comments). Bots are left out. Counts are exact to the day, unlike the
# list's whole months. In an organisation, archived repositories and ones
# with no issues, no push in the window and nothing open are skipped.
def github_activity(repos, is_org, since)
  stamp = "#{since}T00:00:00Z"
  repos = repos.select do |r|
    !r['archived'] && r['has_issues'] != false &&
      (r['pushed_at'].to_s >= stamp || r['open_issues_count'].to_i > 0)
  end if is_org
  human = ->(x) { x['user'] && x['user']['type'] != 'Bot' && x['created_at'].to_s >= stamp }
  activity = { 'since' => since.to_s, 'opened' => 0, 'comments' => 0, 'truncated' => false }
  openers = Set.new
  commenters = Set.new
  repos.each do |r|
    base = "repos/#{r['full_name']}"
    issues, t1 = github_listing("#{base}/issues?state=all&since=#{stamp}")
    comments, t2 = github_listing("#{base}/issues/comments?since=#{stamp}")
    reviews, t3 = github_listing("#{base}/pulls/comments?since=#{stamp}")
    opened = issues.select(&human)
    commented = comments.select(&human) + reviews.select(&human)
    activity['opened'] += opened.size
    activity['comments'] += commented.size
    openers.merge(opened.map { |x| x['user']['login'].downcase })
    commenters.merge(commented.map { |x| x['user']['login'].downcase })
    activity['truncated'] ||= (t1 || t2 || t3)
  end
  activity['openers'] = openers.size
  activity['commenters'] = commenters.size
  activity['people'] = (openers | commenters).size # someone can do both
  activity
end

# Adds github_link (and, given a token, github_stats and github_activity)
# to each group
def add_github(results, since = Date.today - 105)
  warn 'GITHUB_TOKEN is not set; gathering repository links but no stats' unless ENV['GITHUB_TOKEN']
  results.each_value do |group|
    group['github_link'] = fetch_github_link(group['home'])
    group.delete('github_stats')
    group.delete('github_activity')
    next unless group['github_link'] && ENV['GITHUB_TOKEN']
    repos, is_org = github_repos(group['github_link'])
    next unless repos
    group['github_stats'] = github_stats(repos, is_org)
    group['github_activity'] = github_activity(repos, is_org, since)
  end
end

if $PROGRAM_NAME == __FILE__
  case ARGV[0]
  when '--recluster'
    # Reassign clusters in an existing data file, without touching w3.org's lists
    data = JSON.parse(File.read(ARGV[1] || 'data.json'))
    data['results'].each_value { |g| g['cluster'] = cluster_for(g['name']) }
    puts JSON.pretty_generate(data)
  when '--github'
    # Refresh only the GitHub fields of an existing data file
    data = JSON.parse(File.read(ARGV[1] || 'data.json'))
    add_github(data['results'])
    puts JSON.pretty_generate(data)
  else
    puts main(Date.today - 105)
  end
end
