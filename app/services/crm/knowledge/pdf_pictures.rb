# Added to the text receiver of the PDF gem (see PdfText): how much of a page its
# pictures take, also the ones inside forms. Child process only.
module Crm::Knowledge::PdfPictures
  def picture_share
    box = @page.rectangles[:MediaBox]
    area = (box.width * box.height).abs
    area.positive? ? [@picture_area.to_f / area, 1.0].min : 0.0
  end

  def invoke_xobject(label)
    @state.invoke_xobject(label) do |object|
      object.is_a?(PDF::Reader::FormXObject) ? object.walk(self) : add_picture
    end
  end

  def end_inline_image(*)
    add_picture
  end

  private

  # A picture fills the square from 0,0 to 1,1 of the current coordinates.
  def add_picture
    origin, right, top = [[0, 0], [1, 0], [0, 1]].map { |x, y| @state.ctm_transform(x, y) }
    width = right.zip(origin).map { |a, b| a - b }
    height = top.zip(origin).map { |a, b| a - b }
    @picture_area = @picture_area.to_f + ((width[0] * height[1]) - (width[1] * height[0])).abs
  end
end
