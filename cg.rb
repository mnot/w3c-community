
# based on Sam Ruby's https://gist.github.com/rubys/81f7246ff5e96b504643

require 'open-uri'
require 'nokogiri'
require 'date'
require 'json'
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
    group['messages'] = fetch_list_messages(group['id'], lookback)
#    group['github_link'] = fetch_github_link(group['home'])
#    group['github_stats'] = fetch_github_stats(group['github_link']) if group['github_link']

    group['cluster'] = cluster_for(group['name'])
    results[group['id']] = group
  end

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

def fetch_list_messages(id, start)
  list = "https://lists.w3.org/Archives/Public/public-#{LIST_NAMES.fetch(id, id)}/"
  messages = 0
  begin
    list_doc = get_html(list)
    list_doc.search('tbody tr').each do |tr|
      next if tr.at('td').text == 'n/a'
      date=Date.parse(tr.at('td').text)
      messages += tr.search('td').last.text.to_i if date > start
    end
  rescue
    warn "Problem checking mailing list for #{id}"
    messages = nil
  end
  return messages
end

def fetch_github_link(cg_home)
  begin
    cg_doc = get_html(cg_home)
  rescue
    warn "Problem checking home page <#{id}>"
  end
  issuetrack_icon = cg_doc.css('.issuetracking_icon')[0]
  github_link = nil
  if issuetrack_icon
    github_link = issuetrack_icon.css('a')[0]['href']
  end
  return github_link
end

def fetch_github_stats(github_link)
  begin
    github_uri = URI.parse(github_link)
  rescue
    warn "#{github_uri} is not a URI."
    return nil
  end
  if github_uri.hostname != "github.com"
    warn "#{github_link} is not a Github URI."
    return nil
  end
  segments = github_uri.path.split("/")
  while segments[0] == ""
    segments.shift
  end
  org = segments.shift
  is_org = true
  repo = nil
  if segments.length > 0
    is_org = false
    repo = segments.shift
  end
  if is_org
    api_path = "orgs/#{org}/repos"
  else
    api_path = "repos/#{org}/#{repo}"
  end
  begin
    api_uri = URI("https://api.github.com/#{api_path}")
    api_response = Net::HTTP.get(api_uri)
    api_json = JSON.parse(api_response)
  rescue
    warn "Problem with github API request for #{api_path}"
    return nil
  end
  if is_org
    api_json.sort_by! do |item|
        item['watchers_count'].to_i
    end 
    repo = api_json.last
  else
    repo = api_json
  end
  
  github_stats = {
    'repo_name' => repo['name'],
    'stargazers' => repo['stargazers_count'].to_i,
    'watchers' => repo['watchers_count'].to_i,
    'subscribers' => repo['subscribers_count'].to_i,
    'forks' => repo['forks_count'].to_i
  }
  return github_stats
end

#puts fetch_github_stats(fetch_github_link("https://www.w3.org/community/webassembly/"))
if ARGV[0] == '--recluster'
  # Reassign clusters in an existing data file, without touching w3.org
  data = JSON.parse(File.read(ARGV[1] || 'data.json'))
  data['results'].each_value { |g| g['cluster'] = cluster_for(g['name']) }
  puts JSON.pretty_generate(data)
else
  start = Date.today - 105
  puts main(start)
end
