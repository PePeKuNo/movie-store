class TrailersController < ApplicationController
  def show
    movie = Catalog.movie(ShowcaseParams.parse(params.permit(:region, :seed)), [ params[:index].to_i, 1 ].max)
    renderer = TrailerRenderer.new(TrailerRecipe.for(movie), patient: false)
    path = params[:format] == "jpg" ? renderer.poster_path : renderer.mp4_path
    redirect_to TrailerRenderer.public_url(path)
  rescue TrailerRenderer::Busy
    response.set_header("Retry-After", "4")
    head :service_unavailable
  rescue TrailerRenderer::Error => e
    Rails.logger.error(e.message)
    head :service_unavailable
  end
end
