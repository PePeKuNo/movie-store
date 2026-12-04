module ShowcaseHelper
  def trailer_url_for(movie, format)
    trailer_path(region: movie.region, seed: movie.seed, index: movie.index, format:)
  end

  def gallery_batch_frame(showcase)
    turbo_frame_tag "batch-#{showcase.page}", src: root_path(showcase.to_query(page: showcase.page)),
                    loading: :lazy, class: "batch" do
      tag.div(class: "loader") { tag.span }
    end
  end
end
