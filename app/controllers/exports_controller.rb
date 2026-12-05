class ExportsController < ApplicationController
  # Streamed entry by entry: a page of trailers takes minutes on a small server, longer than
  # proxies such as Cloudflare wait for the first byte of a response.
  def show
    showcase = ShowcaseParams.parse(params.permit(:region, :seed, :page))
    movies = Catalog.new(showcase).movies
    return render plain: "Export unavailable: trailers cannot be rendered here", status: :service_unavailable unless TrailerRenderer.ready?

    names = Hash.new(0)
    zip_kit_stream(filename: "trailers-#{showcase.region}-#{showcase.seed}-page-#{showcase.page}.zip") do |zip|
      movies.each_slice(TrailerRenderer.parallel_renders) do |batch|
        render_batch(batch).each do |movie, path|
          zip.write_stored_file(unique_name(movie.title, names)) do |sink|
            File.open(path, "rb") { IO.copy_stream(it, sink) }
          end
        end
      end
    end
  end

  private

  def render_batch(movies)
    threads = movies.map do |movie|
      Thread.new { Rails.application.executor.wrap { TrailerRenderer.new(TrailerRecipe.for(movie)).mp4_path } }
    end
    paths = ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.map(&:value) }
    movies.zip(paths)
  end

  def unique_name(title, names)
    base = title.gsub(%r{[/\\:*?"<>|]}, " ").squeeze(" ").strip
    names[base] += 1
    names[base] == 1 ? "#{base}.mp4" : "#{base} (#{names[base]}).mp4"
  end
end
