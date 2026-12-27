class Code2cad < Formula
  desc "Live viewer for parametric CAD written in Swift with OpenCascade"
  homepage "https://github.com/letCAD/Studio"
  license "MIT"
  head "https://github.com/letCAD/Studio.git", branch: "main"

  depends_on xcode: ["16.3", :build]
  depends_on :macos

  def install
    # projects are compiled against these sources, so they stay installed
    libexec.install Dir["*"]
    cd libexec do
      system "swift", "build", "--disable-sandbox", "--configuration", "release", "--product", "c2c"
      # OpenCascade and the viewer, once for all projects: they can't write here later
      system "swift", "build", "--disable-sandbox", "--configuration", "release", "--product", "StudioLibrary"
      system ".build/release/c2c", "prepare"
    end
    bin.install_symlink libexec/".build/release/c2c" => "letcad"
    bin.install_symlink libexec/".build/release/c2c"
  end

  def caveats
    <<~EOS
      letcad compiles the project you open, so it needs Swift 6.1 or later (Xcode 16.3 or its command line tools).
    EOS
  end

  test do
    assert_match "letcad build", shell_output("#{bin}/letcad help")
  end
end
