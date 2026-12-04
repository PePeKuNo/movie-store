class ExportsController < ApplicationController
  PARALLEL_RENDERS = 4

  def show
    showcase = ShowcaseParams.parse(params.permit(:region, :seed, :page))
    movies = Catalog.new(showcase).movies
    send_data zip(movies), type: "application/zip",
              filename: "trailers-#{showcase.region}-#{showcase.seed}-page-#{showcase.page}.zip"
  rescue TrailerRenderer::Error => e
    render plain: "Export unavailable: #{e.message}", status: :service_unavailable
  end

  private

  def zip(movies)
    renderers = movies.map { TrailerRenderer.new(TrailerRecipe.for(it)) }
    paths = renderers.each_slice(PARALLEL_RENDERS).flat_map { render_batch(it) }
    names = Hash.new(0)
    Zip::OutputStream.write_buffer do |zip|
      movies.zip(paths).each do |movie, path|
        zip.put_next_entry(unique_name(movie.title, names))
        zip.write(File.binread(path))
      end
    end.string
  end

  def render_batch(renderers)
    threads = renderers.map { |r| Thread.new { Rails.application.executor.wrap { r.mp4_path } } }
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.map(&:value) }
  end

  def unique_name(title, names)
    base = title.gsub(%r{[/\\:*?"<>|]}, " ").squeeze(" ").strip
    names[base] += 1
    names[base] == 1 ? "#{base}.mp4" : "#{base} (#{names[base]}).mp4"
  end
end
