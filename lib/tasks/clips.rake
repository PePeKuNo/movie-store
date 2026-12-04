require "net/http"
require "open3"

# Builds the trailer clip pack once: searches Pixabay for every query in
# config/clip_queries.yml, normalizes each video to a 4.2 s silent 640x360 clip and
# freezes the list in config/clips.yml. Runtime never calls Pixabay.
namespace :clips do
  desc "Download and normalize the trailer clip pack (needs PIXABAY_API_KEY and ffmpeg)"
  task fetch: :environment do
    key = ENV.fetch("PIXABAY_API_KEY") { abort "Set PIXABAY_API_KEY (free key at https://pixabay.com/api/docs/)" }
    config = YAML.load_file(Rails.root.join("config/clip_queries.yml"))
    manifest_path = Rails.root.join("config/clips.yml")
    dir = Rails.root.join("vendor/clips")
    manifest = (manifest_path.exist? ? YAML.load_file(manifest_path) : []).select { valid_clip?(dir.join(it["file"])) }
    by_id = manifest.index_by { it["pixabay_id"] }
    (Dir[dir.join("*.mp4")].map { File.basename(it) } - manifest.map { it["file"] }).each { File.delete(dir.join(it)) }

    config["tags"].each do |tag, queries|
      queries.each do |query|
        taken = manifest.count { it["tags"].first == tag && it["query"] == query }
        search(key, query).each do |video|
          break if taken >= config["per_query"]
          next if video["duration"].to_i < 6

          if (entry = by_id[video["id"]])
            entry["tags"] |= [ tag ]
            next
          end
          file = "#{tag}-#{video['id']}.mp4"
          source = %w[tiny small medium].map { video.dig("videos", it) }.find { it && it["width"].to_i >= 960 } or next
          normalize(source["url"], dir.join(file)) or next
          entry = { "file" => file, "tags" => [ tag ], "query" => query, "duration" => 4.2, "pixabay_id" => video["id"],
                    "author" => video["user"], "url" => video["pageURL"] }
          manifest << entry
          by_id[video["id"]] = entry
          taken += 1
          puts "#{file}  (#{query})"
        end
        File.write(manifest_path, manifest.to_yaml)
      end
    end
    puts "#{manifest.size} clips in #{manifest_path}"
  end

  # Pixabay allows 100 requests a minute and asks for no bursts; one search per second is plenty.
  def search(key, query)
    sleep 1
    uri = URI("https://pixabay.com/api/videos/")
    uri.query = URI.encode_www_form(key:, q: query, video_type: "film", safesearch: true, per_page: 20)
    response = Net::HTTP.get_response(uri)
    abort "Pixabay: #{response.code} #{response.body[0, 200]}" unless response.is_a?(Net::HTTPSuccess)
    JSON.parse(response.body)["hits"].select { it["videos"].dig("tiny", "width").to_i >= it["videos"].dig("tiny", "height").to_i }
  end

  def normalize(url, target)
    _, status = Open3.capture2e("ffmpeg", "-y", "-loglevel", "error", "-nostdin", "-ss", "1", "-t", "4.2", "-i", url,
                                "-an", "-vf", "scale=640:360:force_original_aspect_ratio=increase,crop=640:360,fps=24",
                                "-c:v", "libx264", "-preset", "slow", "-crf", "29", "-pix_fmt", "yuv420p",
                                "-movflags", "+faststart", target.to_s)
    status.success? && valid_clip?(target)
  end

  # Some sources make ffmpeg exit 0 with an empty file; require real frames.
  def valid_clip?(path)
    out, = Open3.capture2("ffprobe", "-v", "error", "-select_streams", "v", "-count_packets",
                          "-show_entries", "stream=nb_read_packets", "-of", "csv=p=0", path.to_s)
    out.to_i >= 90
  end
end
