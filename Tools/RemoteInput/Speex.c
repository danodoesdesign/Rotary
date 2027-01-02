// Decode one matched Speex frame to caller-owned mono PCM.
#include <libavcodec/avcodec.h>
#include <libavutil/channel_layout.h>
#include <libavutil/intreadwrite.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
typedef struct Meter { AVCodecContext *ctx; AVPacket *p; AVFrame *f; } Meter;
void close_meter(Meter *m) {
    if(!m) return;
    avcodec_free_context(&m->ctx); av_packet_free(&m->p); av_frame_free(&m->f); free(m);
}
Meter *open_meter(void) {
    av_log_set_level(AV_LOG_QUIET);
    const AVCodec *codec=avcodec_find_decoder(AV_CODEC_ID_SPEEX);
    Meter *m=calloc(1,sizeof *m);
    if (!m || !codec) goto fail;
    m->ctx=avcodec_alloc_context3(codec); m->f=av_frame_alloc(); m->p=av_packet_alloc();
    if(!m->ctx || !m->f || !m->p) goto fail;
    AVCodecContext *c=m->ctx;
    c->sample_rate=16000;
    av_channel_layout_default(&c->ch_layout,1);
    uint8_t *h=c->extradata=av_mallocz(80+AV_INPUT_BUFFER_PADDING_SIZE);
    if(!h) goto fail;
    c->extradata_size=80;
    memcpy(h,"Speex   ",8);memcpy(h+8,"1.2.1",5);
    AV_WL32(h+28,1); AV_WL32(h+32,80); AV_WL32(h+36,16000);
    AV_WL32(h+40,1);AV_WL32(h+44,4); AV_WL32(h+48,1);
    AV_WL32(h+52,0xffffffffU); AV_WL32(h+56,320);AV_WL32(h+64,1);
    if(avcodec_open2(c,codec,NULL)<0) goto fail;
    return m;
fail: close_meter(m); return NULL;
}
int decode_frame(Meter *m,const unsigned char *src,int len,double *rms, int16_t *dst) {
    if(!m || !src || len<1 || len>70 || !rms || !dst) return -1;
    AVPacket *p=m->p; AVFrame *f=m->f;
    if(av_new_packet(p,len)<0) return -2;
    memcpy(p->data,src,len);
    int ok=avcodec_send_packet(m->ctx,p);
    av_packet_unref(p);
    if(ok<0) { avcodec_flush_buffers(m->ctx); return -3; }
    if(avcodec_receive_frame(m->ctx,f)<0) return -4;
    int n=f->nb_samples;
    double sum=0;
    if(n!=320 || f->ch_layout.nb_channels!=1 || f->sample_rate!=16000) n=-5;
    else for(int i=0;i<n;i++){
        double v;
        if(f->format==AV_SAMPLE_FMT_FLTP || f->format==AV_SAMPLE_FMT_FLT) v=((float*)f->data[0])[i];
        else if(f->format==AV_SAMPLE_FMT_S16P||f->format==AV_SAMPLE_FMT_S16) v=((short*)f->data[0])[i]/32768.;
        else {n=-6;break;}
        if (!isfinite(v)) { n=-7;break; }
        dst[i]=(int16_t)lrint(fmin(32767.0,fmax(-32768.0,32768*v)));
        sum+=v*v;
    }
    if(n>0 && isfinite(sum)) *rms=sqrt(sum/n); else if(n>0)n=-7;
    av_frame_unref(f);
    // A packet can contain padding. Drain the decoder before the next packet.
    for(int i=0;i<128;i++) {
        int status=avcodec_receive_frame(m->ctx,f);
        if(status==AVERROR(EAGAIN)) break;
        if(status<0) { avcodec_flush_buffers(m->ctx); break; }
        av_frame_unref(f);
    }
    return n;
}
