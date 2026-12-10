export default {
    port: 4000,
    db: {
        host: 'localhost',
        port: 3306,
        user: 'root',
        password: '',
        database: 'notpad',
    },
    aliOss: {
        accessKeyId: '',
        accessKeySecret: '',
        endpoint: 'https://oss-cn-beijing.aliyuncs.com',
        region: 'cn-beijing',
        bucket: '',
        publicHost: '',
        paths: {
            image: 'image_bed',
            file: 'file'
        }
    },
    /** Jina Reader (r.jina.ai)，用于书签抓取网页标题与摘要 */
    jina: {
        apiKey: ''
    },
    /** 认证相关配置（可选） */
    auth: {
        /** 是否允许开放注册，默认 true（也可通过环境变量 ALLOW_REGISTER=false 关闭） */
        allowRegister: true,
        /** 会话令牌滑动有效期（天），默认 90，设为 0 表示永不过期 */
        tokenTtlDays: 90,
    },
};
