/* ARM64 Android: verify media-request allocation, not codec playback. */
#include <linux/media.h>
#include <linux/videodev2.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/ioctl.h>
void run(long *sp) {
    if (sp[0] != 3) exit(2);
    int media = open((char *)sp[2], O_RDWR | O_CLOEXEC);
    int video = open((char *)sp[3], O_RDWR | O_CLOEXEC);
    int request = -1;
    printf("uid=%u media=%d video=%d\n",getuid(),media,video);
    if (media < 0 || video < 0 || ioctl(media,MEDIA_IOC_REQUEST_ALLOC,&request)) exit(1);
    printf("MEDIA_IOC_REQUEST_ALLOC OK: %d\n",request);
    close(request);
    struct v4l2_fmtdesc f = {.type=V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE};
    while (!ioctl(video,VIDIOC_ENUM_FMT,&f)) {
        printf("%.4s %s\n",(char *)&f.pixelformat,f.description);
        f.index++;
    }
    close(media); close(video); exit(f.index ? 0 : 3);
}
__asm__(".text\n.global _start\n_start:\nmov x0,sp\nbl run\n");
