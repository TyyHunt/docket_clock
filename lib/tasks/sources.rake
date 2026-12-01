namespace :sources do
  desc "Apply a kept fetch body again as a new fetch, after a parser fix"
  task :reparse, [ :fetch_id ] => :environment do |_task, args|
    original = Sources::Fetch.find(args.fetch(:fetch_id))
    abort "Fetch #{original.id} kept no body to reparse." unless original.body

    fetch = Sources.reparse(original)
    puts "Fetch #{fetch.id} reparsed fetch #{original.id}: #{fetch.status}, #{fetch.records_applied} applied."
  end
end
