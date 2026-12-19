.PHONY: doctor-linux download-linux linux weston-nv15

download: download-linux
download-linux:
	bash weston-nv15/build.sh download

doctor-linux:
	bash weston-nv15/build.sh doctor

linux: weston-nv15
weston-nv15: download-linux
	bash weston-nv15/build.sh build
