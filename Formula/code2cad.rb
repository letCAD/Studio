class Code2cad < Formula
  desc "Live viewer for parametric CAD written in Swift with OpenCascade"
  homepage "https://github.com/s4cha/code2CAD"
  license "MIT"
  head "https://github.com/s4cha/code2CAD.git", branch: "main"

  depends_on xcode: ["16.3", :build]
  depends_on :macos

  def install
    # projects are compiled against these sources, so they stay installed
    libexec.install Dir["*"]
    cd libexec do
      system "swift", "build", "--disable-sandbox", "--configuration", "release", "--product", "c2c"
    end
    bin.install_symlink libexec/".build/release/c2c"
  end

  def caveats
    <<~EOS
      c2c compiles the project you open, so it needs Swift 6.1 or later (Xcode 16.3 or its command line tools).
      The first time a project is opened takes a minute or two.
    EOS
  end

  test do
    assert_match "c2c build", shell_output("#{bin}/c2c help")
  end
end
